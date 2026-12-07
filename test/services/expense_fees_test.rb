# frozen_string_literal: true

require "test_helper"

class ExpenseFeesTest < ActiveSupport::TestCase
  setup do
    @john = create_user(name: "John", username: "johnef")
    @alice = create_user(name: "Alice", username: "aliceef")
    @group = create_group(members: [ @john, @alice ], creator: @john)
  end

  def params(amount: "1000", fees: [], **extra)
    { description: "Dinner", currency_code: "PHP", amount:, split_method: "equal",
      payers: [ { user_id: @john.id, amount: } ],
      participants: [ @john, @alice ].map { { user_id: _1.id } }, fees: }.merge(extra)
  end

  def create(**) = ExpenseCreator.call(group: @group, actor: @john, params: params(**))
  def shares(expense) = expense.expense_splits.to_h { [ _1.user_id, _1.amount_minor ] }

  test "a shared fee goes on in proportion to what each person ate" do
    expense = create(amount: "900", split_method: "fixed",
                     participants: [ { user_id: @john.id, split_value: "600" }, { user_id: @alice.id, split_value: "300" } ],
                     fees: [ { amount: "90", label: "Service charge" } ]).expense

    assert_equal 99_000, expense.amount_minor
    assert_equal({ @john.id => 66_000, @alice.id => 33_000 }, shares(expense))
    assert_equal [ 99_000 ], expense.expense_payers.map(&:amount_minor)
    assert_equal [ "Service charge" ], expense.expense_fees.map(&:label)
  end

  test "a fee on one person is theirs alone, and whoever paid the bill paid it" do
    expense = create(fees: [ { amount: "50", label: "Foreign bank fee", user_id: @alice.id } ]).expense

    assert_equal({ @john.id => 50_000, @alice.id => 55_000 }, shares(expense))
    assert_equal [ [ 105_000, 5_000 ] ], expense.expense_payers.map { [ _1.amount_minor, _1.fee_minor ] }
  end

  test "two payers carry the fees in proportion to what they paid" do
    expense = create(payers: [ { user_id: @john.id, amount: "750" }, { user_id: @alice.id, amount: "250" } ],
                     fees: [ { amount: "100" } ]).expense

    paid = expense.expense_payers.to_h { [ _1.user_id, [ _1.amount_minor, _1.fee_minor ] ] }
    assert_equal({ @john.id => [ 82_500, 7_500 ], @alice.id => [ 27_500, 2_500 ] }, paid)
  end

  test "a fee can't go on someone who isn't on the expense" do
    stranger = create_user(name: "Bea", username: "beaef")
    result = create(fees: [ { amount: "50", user_id: stranger.id } ])

    assert_includes result.errors, "A fee can only go on someone on the expense"
  end

  test "editing without the fees takes them back off" do
    expense = create(fees: [ { amount: "50" } ]).expense
    ExpenseUpdater.call(expense:, actor: @john, params: params)

    assert_equal 100_000, expense.reload.amount_minor
    assert_empty expense.expense_fees
    assert_equal [ 0 ], expense.expense_payers.map(&:fee_minor)
  end
end
