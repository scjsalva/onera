# frozen_string_literal: true

require "test_helper"

class InstallmentPlanWriterTest < ActiveSupport::TestCase
  setup do
    @john = create_user(name: "John", username: "johnip")
    @alice = create_user(name: "Alice", username: "aliceip")
    @bea = create_user(name: "Bea", username: "beaip")
    @group = create_group(members: [ @john, @alice, @bea ], creator: @john)
  end

  def params(amount: "1000", terms: 3, start_on: Date.current, **extra)
    { description: "Laptop", currency_code: "PHP", amount:, split_method: "equal",
      payers: [ { user_id: @john.id, amount: } ],
      participants: [ @john, @alice, @bea ].map { { user_id: _1.id } },
      installments: { terms:, start_on: start_on.to_s } }.merge(extra)
  end

  def write(**) = InstallmentPlanWriter.call(group: @group, actor: @john, params: params(**))
  def edit(expense, **) = InstallmentPlanWriter.call(expense:, actor: @john, params: params(**))
  def alice_net = BalanceCalculator.new(@group).standing_for(@alice.id).positions.sum(&:net_minor)

  test "writes every installment up front, a month apart, adding back to the whole" do
    start = Date.new(2026, 1, 31)
    result = write(terms: 3, start_on: start)

    assert result.success?, result.errors.to_sentence
    plan = result.expense.installment_plan
    assert_equal [ Date.new(2026, 1, 31), Date.new(2026, 2, 28), Date.new(2026, 3, 31) ], plan.expenses.map(&:spent_on)
    assert_equal [ "Laptop (1/3)", "Laptop (2/3)", "Laptop (3/3)" ], plan.expenses.map(&:description)
    assert_equal 100_000, plan.expenses.sum(&:amount_minor)
    plan.expenses.each do |installment|
      assert_equal installment.amount_minor, installment.expense_splits.sum(&:amount_minor)
      assert_equal installment.amount_minor, installment.expense_payers.sum(&:amount_minor)
    end
  end

  test "a plan created on hold is held whole, and months added later join the hold" do
    first = write(hold: "1").expense
    assert first.installment_plan.expenses.all?(&:held?)

    edit(first, terms: 5)

    assert_equal 5, first.installment_plan.expenses.count
    assert first.installment_plan.expenses.reload.all?(&:held?)
  end

  test "nobody's share of the plan drifts by a rounding cent" do
    plan = write(amount: "100", terms: 7).expense.installment_plan
    shares = plan.expenses.flat_map(&:expense_splits).group_by(&:user_id).transform_values { |s| s.sum(&:amount_minor) }

    assert_equal [ 3334, 3333, 3333 ], [ @john, @alice, @bea ].map { shares[_1.id] }
  end

  test "an installment counts towards balances only once its date arrives" do
    write(terms: 3, start_on: Date.current - 1.month)

    assert_equal(-22_222, alice_net, "only the two months that have arrived count")
    travel_to(Date.current + 1.month) { assert_equal(-33_333, alice_net) }
  end

  test "a month arrives at midnight in Manila, not in UTC" do
    travel_to(Time.find_zone("Asia/Manila").parse("2026-12-08 01:00")) do
      first = write(terms: 2, start_on: Date.new(2026, 12, 8)).expense

      refute first.upcoming?
      assert_equal(-16_667, alice_net)
    end
  end

  test "lists show what has arrived and the first installment of a plan still to start" do
    write(terms: 3, start_on: Date.current + 1.month)

    assert_equal [ 1 ], @group.expenses.listed.map(&:installment_number)
    assert_equal 0, alice_net
  end

  test "turns an existing expense into the first installment" do
    expense = add_expense(group: @group, actor: @john, amount: "1000",
                          payers: [ { user_id: @john.id, amount: "1000" } ],
                          participants: [ @john, @alice, @bea ].map { { user_id: _1.id } })
    result = edit(expense, terms: 2)

    assert result.success?, result.errors.to_sentence
    assert_equal 1, expense.reload.installment_number
    assert_equal 2, expense.installment_plan.expenses.count
  end

  test "editing regenerates the plan in place, voiding months it no longer has and restoring them" do
    first = write(terms: 4).expense
    ids = first.installment_plan.expenses.map(&:id)

    edit(first, terms: 2, amount: "600")
    plan = first.reload.installment_plan
    assert_equal ids, plan.expenses.map(&:id), "rows are edited, never replaced"
    assert_equal [ false, false, true, true ], plan.expenses.map(&:voided?)
    assert_equal 60_000, plan.expenses.active.sum(:amount_minor)

    edit(first, terms: 3)
    assert_equal [ false, false, false, true ], plan.reload.expenses.map(&:voided?)
    assert_equal "restored", plan.expenses.third.revisions.recent_first.first.action
  end

  test "voiding an installment voids the plan, and restoring brings it back" do
    plan = write(terms: 3).expense.installment_plan

    ExpenseVoider.new(expense: plan.expenses.second, actor: @john).call
    assert plan.expenses.reload.all?(&:voided?)

    ExpenseVoider.new(expense: plan.expenses.first, actor: @john).restore
    assert plan.expenses.reload.none?(&:voided?)
  end

  test "a voided plan is not edited back to life" do
    first = write(terms: 3).expense
    ExpenseVoider.new(expense: first, actor: @john).call

    refute edit(first.reload, terms: 3).success?
    assert first.installment_plan.expenses.reload.all?(&:voided?)
  end

  test "a fee sits on top of the month it was put on, shared like the rest of the plan" do
    plan = write(amount: "900", terms: 3, installments: {
      terms: 3, start_on: Date.current.to_s,
      fees: { "0" => { number: "2", amount: "30", label: "Processing" } }
    }).expense.installment_plan

    assert_equal [ 30_000, 33_000, 30_000 ], plan.expenses.map(&:amount_minor)
    assert_equal [ 11_000 ] * 3, plan.expenses.second.expense_splits.map(&:amount_minor)
    assert_equal 33_000, plan.expenses.second.expense_payers.sum(&:amount_minor)
    assert_equal [ { number: 2, amount: "30", label: "Processing" } ], plan.fees
    assert_equal "30", plan.form_values.dig(:installments, :fees, 0, :amount)
  end

  test "editing a plan without its fee takes the fee back off" do
    first = write(terms: 2, installments: { terms: 2, start_on: Date.current.to_s,
                                             fees: [ { number: 1, amount: "50" } ] }).expense
    edit(first, terms: 2)

    assert_equal 100_000, first.installment_plan.expenses.reload.sum(&:amount_minor)
  end

  test "refuses a fee on a month the plan does not have, or of nothing" do
    bad_month = write(terms: 2, installments: { terms: 2, start_on: Date.current.to_s, fees: [ { number: 3, amount: "5" } ] })
    nothing = write(terms: 2, installments: { terms: 2, start_on: Date.current.to_s, fees: [ { number: 1, amount: "0" } ] })

    assert_match(/from 1 to 2/, bad_month.errors.join)
    assert_match(/above zero/, nothing.errors.join)
  end

  test "refuses a plan it cannot split" do
    assert_match(/between 2 and 120/, write(terms: 1).errors.join)
    assert_match(/too small/, write(amount: "0.02", terms: 3).errors.join)
    assert_equal 0, InstallmentPlan.count
  end

  test "one notification for the plan, not one per month" do
    assert_difference -> { Notification.count }, 2 do
      write(terms: 6)
    end
  end
end
