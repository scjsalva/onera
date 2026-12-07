# frozen_string_literal: true

require "test_helper"

class RangeDueTest < ActiveSupport::TestCase
  setup do
    @ann = create_user(name: "Ann", username: "annrd")
    @ben = create_user(name: "Ben", username: "benrd")
    Friendship.request(from: @ann, to: @ben).accept!
    @nov = Date.new(2026, 11, 1)..Date.new(2026, 11, 15)
  end

  def direct(paid_by:, on:, amount: "500")
    ExpenseCreator.call(owner: paid_by, actor: paid_by, params: {
      description: "Direct", currency_code: "PHP", amount:, spent_on: on, split_method: "equal",
      payers: [ { user_id: paid_by.id, amount: } ],
      participants: [ { user_id: @ann.id }, { user_id: @ben.id } ]
    }).tap { raise _1.errors.join(", ") unless _1.success? }
  end

  def pay(from:, to:, amount:, dates: nil)
    SettlementCreator.call(group: nil, actor: from, params: {
      payer_id: from.id, recipient_id: to.id, currency_code: "PHP", amount:, settled_on: Date.current,
      covers_from: dates&.begin, covers_to: dates&.end
    }).tap { raise _1.errors.join(", ") unless _1.success? }
  end

  def due(dates = @nov) = RangeDue.call(debtor: @ben, creditor: @ann, currency: php, dates:).minor

  test "counts only expenses dated in the range, both ends included" do
    direct(paid_by: @ann, on: @nov.begin)
    direct(paid_by: @ann, on: @nov.end)
    direct(paid_by: @ann, on: @nov.end + 1)

    assert_equal 50_000, due
  end

  test "nets what is owed the other way" do
    direct(paid_by: @ann, on: @nov.begin, amount: "800")
    direct(paid_by: @ben, on: @nov.begin + 1, amount: "300")

    assert_equal 25_000, due
  end

  test "takes off payments already made for overlapping dates, not ones for other dates or none" do
    direct(paid_by: @ann, on: @nov.begin, amount: "1000")
    pay(from: @ben, to: @ann, amount: "100", dates: (@nov.begin + 3)..(@nov.end + 10))
    pay(from: @ben, to: @ann, amount: "50", dates: Date.new(2026, 10, 1)..Date.new(2026, 10, 31))
    pay(from: @ben, to: @ann, amount: "70")

    assert_equal 40_000, due
  end

  test "never suggests a negative payment" do
    direct(paid_by: @ann, on: @nov.begin, amount: "100")
    pay(from: @ben, to: @ann, amount: "500", dates: @nov)

    assert_equal 0, due
  end

  test "includes installments dated in the range before they arrive" do
    InstallmentPlanWriter.call(owner: @ann, actor: @ann, params: {
      description: "Phone", currency_code: "PHP", amount: "1200", split_method: "equal",
      payers: [ { user_id: @ann.id, amount: "1200" } ],
      participants: [ { user_id: @ann.id }, { user_id: @ben.id } ],
      installments: { terms: 12, start_on: Date.current + 1.month }
    })

    assert_equal 15_000, due((Date.current + 1.month)..(Date.current + 3.months))
  end
end
