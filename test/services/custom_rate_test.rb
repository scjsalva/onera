# frozen_string_literal: true

require "test_helper"

class CustomRateTest < ActiveSupport::TestCase
  setup do
    @john = create_user(name: "John", username: "johncr")
    @alice = create_user(name: "Alice", username: "alicecr")
    @group = create_group(members: [ @john, @alice ], creator: @john, currency: "PHP")
  end

  def sgd(amount: "100", **extra)
    add_expense(group: @group, actor: @john, amount:, currency_code: "SGD",
                payers: [ { user_id: @john.id, amount: } ],
                participants: [ @john, @alice ].map { |u| { user_id: u.id } }, **extra)
  end

  test "a typed rate converts the expense and is kept as its own" do
    expense = sgd(exchange_rate: "50")

    assert_equal [ "custom", BigDecimal("50"), 500_000 ],
                 [ expense.rate_source, expense.exchange_rate, expense.base_amount_minor ]
    assert_equal 500_000, expense.expense_splits.sum(:base_amount_minor)
    refute expense.rate_locked?
  end

  test "what the bank charged works the rate out exactly" do
    expense = sgd(converted_amount: "4933.57")

    assert_equal [ "custom", BigDecimal("49.3357"), 493_357 ],
                 [ expense.rate_source, expense.exchange_rate, expense.base_amount_minor ]
  end

  test "fees are part of what was charged, so the rate comes out of the whole bill" do
    expense = sgd(converted_amount: "5100", fees: [ { amount: "2", label: "Card fee" } ])

    assert_equal [ BigDecimal("50"), 510_000 ], [ expense.exchange_rate, expense.base_amount_minor ]
  end

  test "an awkward amount still converts to exactly what was charged" do
    expense = sgd(amount: "33.33", converted_amount: "1643.21")

    assert_equal 164_321, expense.base_amount_minor
  end

  test "without a rate the expense stays an estimate" do
    expense = sgd

    assert_equal "indicative", expense.rate_source
  end

  test "a converted expense takes the amount charged and stays converted" do
    expense = sgd
    RateLocker.call(group: @group, actor: @john, rates: { "SGD" => "45" })

    ExpenseUpdater.call(expense: expense.reload, actor: @john, params: {
      description: "Edited", currency_code: "SGD", amount: "100",
      spent_on: Date.current, split_method: "equal", converted_amount: "4933.57",
      payers: [ { user_id: @john.id, amount: "100" } ],
      participants: [ @john, @alice ].map { |u| { user_id: u.id } }
    })
    expense.reload

    assert_equal [ "locked", BigDecimal("49.3357"), 493_357 ],
                 [ expense.rate_source, expense.exchange_rate, expense.base_amount_minor ]
  end

  test "converting uses each expense's own rate, and the latest rate for the rest" do
    txn1 = sgd(amount: "100", exchange_rate: "50")
    txn2 = sgd(amount: "200")

    review = RateLocker.review(@group, rates: { "SGD" => "48" })
    assert_equal [ [ txn1.id, true, 500_000 ], [ txn2.id, false, 960_000 ] ],
                 review.map { [ _1.expense.id, _1.custom?, _1.converted_minor ] }

    RateLocker.call(group: @group, actor: @john, rates: { "SGD" => "48" })

    assert_equal [ BigDecimal("50"), 500_000 ], [ txn1.reload.exchange_rate, txn1.base_amount_minor ]
    assert_equal [ BigDecimal("48"), 960_000 ], [ txn2.reload.exchange_rate, txn2.base_amount_minor ]
    assert [ txn1, txn2 ].all?(&:rate_locked?)
  end

  test "a currency whose expenses all came with a rate needs none chosen" do
    sgd(exchange_rate: "50")

    assert_empty RateLocker.pending_for(@group)
    assert RateLocker.call(group: @group, actor: @john, rates: {}).success?
  end

  test "one currency counts each expense at its own rate, and converted ones never move" do
    sgd(amount: "100", exchange_rate: "50")
    sgd(amount: "100")
    calculator = BalanceCalculator.new(@group)

    estimate = calculator.consolidated(@group.base_currency, rates: { "SGD" => "40" })
    assert estimate.estimated?
    assert_equal 450_000, estimate.entry_for(@john.id).net_minor

    RateLocker.call(group: @group, actor: @john, rates: { "SGD" => "40" })
    sgd(amount: "100")
    RateLocker.call(group: @group, actor: @john, rates: { "SGD" => "60" })

    after = BalanceCalculator.new(@group).consolidated(@group.base_currency, rates: { "SGD" => "99" })
    refute after.estimated?
    assert_equal 750_000, after.entry_for(@john.id).net_minor
    assert_equal(-750_000, after.entry_for(@alice.id).net_minor)
  end
end
