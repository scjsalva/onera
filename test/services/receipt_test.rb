# frozen_string_literal: true

require "test_helper"

class ReceiptTest < ActiveSupport::TestCase
  setup do
    @john = create_user(name: "John Salva", username: "johnrc")
    @anna = create_user(name: "Anna Cruz", username: "annarc")
    @carl = create_user(name: "Carl Tan", username: "carlrc")
    @group = create_group(members: [ @john, @anna, @carl ], creator: @john, currency: "PHP")
  end

  def spend(payer, amount, people, currency: "PHP", description: "Expense", **extra)
    add_expense(group: @group, actor: payer, amount:, currency_code: currency, description:,
                payers: [ { user_id: payer.id, amount: } ], participants: people.map { { user_id: _1.id } }, **extra)
  end

  test "charges, deductions and a total that matches the balance" do
    spend(@john, "900", [ @john, @anna, @carl ], description: "Dinner")
    spend(@anna, "200", [ @john, @anna ], description: "Taxi")
    spend(@carl, "300", [ @carl, @anna ], description: "Not ours")
    spend(@john, "100", [ @john, @anna ], currency: "SGD", description: "Museum", exchange_rate: "50")
    Settlement.create!(group: @group, payer: @anna, recipient: @john, currency_code: "PHP", amount_minor: 5_000,
                       base_currency_code: "PHP", base_amount_minor: 5_000, exchange_rate: 1, settled_on: Date.current,
                       created_by: @anna)

    receipt = Receipt.new(viewer: @john, other: @anna, group: @group)

    assert_equal [ [ "Dinner", 30_000 ], [ "Museum", 250_000 ] ], receipt.charges.map { [ _1.description, _1.minor ] }.sort
    assert_equal [ [ "Anna paid you", 5_000 ], [ "Taxi", 10_000 ] ], receipt.deductions.map { [ _1.description, _1.minor ] }.sort
    assert_equal 265_000, receipt.total_minor
    refute receipt.estimated?

    debt = BalanceCalculator.new(@group).consolidated(@group.base_currency)
    pairs = debt.source_currencies.flat_map { debt.pairwise(_1.code) }
    owed = pairs.sum { |from, to, minor| [ from, to ] == [ @anna.id, @john.id ] ? minor : ([ from, to ] == [ @john.id, @anna.id ] ? -minor : 0) }
    assert_equal owed, receipt.total_minor
  end

  test "an expense not yet converted is an estimate at today's rate" do
    ExchangeRate.create!(base_currency_code: "SGD", quote_currency_code: "PHP", rate_date: Date.current, rate: 40, source: "manual")
    spend(@john, "100", [ @john, @anna ], currency: "SGD")

    receipt = Receipt.new(viewer: @john, other: @anna, group: @group)

    assert receipt.estimated?
    assert_equal 200_000, receipt.total_minor
  end

  test "across everything it adds every shared group and what is just between the two" do
    spend(@john, "900", [ @john, @anna, @carl ])
    other = create_group(members: [ @john, @anna ], creator: @anna, currency: "PHP")
    add_expense(group: other, actor: @anna, amount: "400", payers: [ { user_id: @anna.id, amount: "400" } ],
                participants: [ @john, @anna ].map { { user_id: _1.id } })

    receipt = Receipt.new(viewer: @john, other: @anna)

    assert_equal 30_000 - 20_000, receipt.total_minor
    assert_equal 2, receipt.lines.size
  end
end
