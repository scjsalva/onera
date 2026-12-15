# frozen_string_literal: true

require "test_helper"

class BudgetSpendTest < ActiveSupport::TestCase
  setup do
    @john = create_user(name: "John", username: "johnspend")
    @alice = create_user(name: "Alice", username: "alicespend")
    @group = create_group(members: [ @john, @alice ], creator: @john, currency: "PHP")
  end

  def split(amount, payer: @john, **params)
    add_expense(group: @group, actor: payer, amount:, payers: [ { user_id: payer.id, amount: } ],
                participants: [ @john, @alice ].map { |u| { user_id: u.id } }, **params)
  end

  def personal(amount, **params)
    result = ExpenseCreator.call(owner: @john, actor: @john, params: {
      description: "Lunch", currency_code: "PHP", amount:, spent_on: Date.current, split_method: "equal", **params
    })
    result.expense
  end

  test "a group budget counts each member's own share of every expense not left out" do
    budget = Budget.create!(name: "Trip", group: @group, currency_code: "PHP", starts_on: Date.current)
    budget.budget_members.create!(user: @john, limit_minor: 300_000)
    budget.budget_members.create!(user: @alice, limit_minor: 500_000)
    split("1000")
    split("400", payer: @alice)
    split("5000").update!(budget_excluded: true)

    spend = BudgetSpend.new(budget)
    john = spend.standing_for(@john)
    assert_equal 70_000, john.spent_minor
    assert_equal 230_000, john.left.minor
    assert_equal 70_000, spend.standing_for(@alice).spent_minor
  end

  test "a personal budget counts only tagged shares, and held ones are coming up" do
    budget = Budget.create!(name: "Food", owner: @john, currency_code: "PHP", starts_on: Date.current, repeat_unit: "month")
    budget.budget_members.create!(user: @john, limit_minor: 50_000)
    tagged = split("1000")
    split("800")
    lunch = personal("450")
    held = personal("200", hold: "1")
    [ tagged, lunch, held ].each { BudgetTag.create!(budget:, expense: it, user: @john) }

    standing = BudgetSpend.new(budget).standing_for(@john)
    assert_equal 95_000, standing.spent_minor
    assert_equal 20_000, standing.coming_up_minor
    assert standing.over?
    assert_equal(-45_000, standing.left.minor)
  end

  test "a share outside this period, or voided, does not count" do
    budget = Budget.create!(name: "Food", owner: @john, currency_code: "PHP", starts_on: 1.month.ago.to_date, repeat_unit: "month")
    budget.budget_members.create!(user: @john, limit_minor: 50_000)
    old = personal("300", spent_on: 1.month.ago.to_date)
    voided = personal("200")
    BudgetTag.create!(budget:, expense: old, user: @john)
    BudgetTag.create!(budget:, expense: voided, user: @john)
    voided.update!(voided_at: Time.current, voided_by: @john)

    assert_equal 0, BudgetSpend.new(budget).standing_for(@john).spent_minor
  end

  test "only someone's own share goes into their own personal budget" do
    budget = Budget.create!(name: "Food", owner: @john, currency_code: "PHP", starts_on: Date.current)
    stranger = create_user(name: "Bob", username: "bobspend")

    refute BudgetTag.new(budget:, expense: split("100"), user: @alice).valid?
    refute BudgetTag.new(budget:, expense: personal("100"), user: stranger).valid?
    refute budget.budget_members.build(user: stranger, limit_minor: 100).valid?
  end

  test "adds up everyone's shares by category and by day, and knows how far through the period it is" do
    budget = Budget.create!(name: "Trip", group: @group, currency_code: "PHP", starts_on: Date.current - 1, ends_on: Date.current + 2)
    budget.budget_members.create!(user: @john, limit_minor: 300_000)
    budget.budget_members.create!(user: @alice, limit_minor: 300_000)
    split("1000", category_id: Category.first.id)
    split("300", spent_on: Date.current - 1)

    spend = BudgetSpend.new(budget)
    assert_equal [ Category.first.name, 100_000 ], spend.by_category.first
    assert_equal [ [ Date.current - 1, 30_000 ], [ Date.current, 100_000 ] ], spend.by_day
    assert_equal 0.5, spend.elapsed_ratio
  end
end
