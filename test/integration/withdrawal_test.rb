# frozen_string_literal: true

require "test_helper"

class WithdrawalTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John", username: "johnwd")
    @alice = create_user(name: "Alice", username: "alicewd")
    @group = create_group(name: "Thailand", members: [ @john, @alice ], creator: @john)
    @thb = Currency.find("THB")
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: @john.username, password: "password" } }
  end

  def withdraw(from:, to:, **extra)
    post group_withdrawals_path(@group), params: { withdrawal: {
      from_amount: from, from_currency_code: "PHP", to_amount: to, to_currency_code: "THB",
      withdrawn_by_id: @alice.id, withdrawn_on: Date.current.to_s
    }.merge(extra) }
  end

  test "settle-up suggests the rate the withdrawals actually got, weighted by size" do
    withdraw(from: "17000", to: "10000")
    withdraw(from: "36000", to: "20000")
    ExpenseCreator.call(group: @group, actor: @john, params: {
      description: "Boat", currency_code: "THB", amount: "1000", split_method: "equal",
      payers: [ { user_id: @alice.id, amount: "1000" } ], participants: [ @john, @alice ].map { { user_id: _1.id } }
    })

    assert_equal BigDecimal("1.766667"), Withdrawal.rate_for(@group, @thb, php)
    assert_equal BigDecimal("1.766667"), RateLocker.pending_for(@group).find { _1.currency.code == "THB" }.suggested_rate
  end

  test "out of the fund, the fund holds the new currency instead" do
    post group_fund_path(@group), params: { fund: { name: "Pot", holder_id: @alice.id } }
    fund = @group.reload.fund
    [ @john, @alice ].each do |user|
      SettlementCreator.call(group: @group, actor: @john, params: {
        payer_id: user.id, recipient_id: fund.account_id, amount: "5000", currency_code: "PHP", settled_on: Date.current.to_s
      })
    end
    withdraw(from: "9000", to: "5000", from_fund: "1")

    assert_equal [ "₱1,000.00", "฿5,000.00" ].sort, fund.cash_left.map(&:format).sort
    assert_equal [ @john, @alice ].map { 500_000 }, [ @john, @alice ].map { BalanceCalculator.new(@group).standing_for(_1.id).positions.sum(&:net_minor) }
  end

  test "the same currency on both sides is refused" do
    assert_no_difference -> { Withdrawal.count } do
      withdraw(from: "100", to: "100", to_currency_code: "PHP")
    end
  end

  test "a withdrawal can be removed" do
    withdraw(from: "1700", to: "1000")
    assert_difference -> { Withdrawal.count }, -1 do
      delete group_withdrawal_path(@group, Withdrawal.last)
    end
  end
end
