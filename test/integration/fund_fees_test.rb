# frozen_string_literal: true

require "test_helper"

class FundFeesTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John", username: "johnff")
    @alice = create_user(name: "Alice", username: "aliceff")
    @group = create_group(name: "Thailand", members: [ @john, @alice ], creator: @john)
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: @john.username, password: "password" } }
    post group_fund_path(@group), params: { fund: { name: "Pot", holder_id: @alice.id } }
    @fund = @group.reload.fund
    [ @john, @alice ].each do |user|
      SettlementCreator.call(group: @group, actor: @john, params: {
        payer_id: user.id, recipient_id: @fund.account_id, amount: "1000", currency_code: "PHP", settled_on: Date.current.to_s
      })
    end
  end

  def spend(john, alice)
    total = (john + alice).to_s
    ExpenseCreator.call(group: @group, actor: @john, params: {
      description: "Market", currency_code: "PHP", amount: total, split_method: "fixed",
      payers: [ { user_id: @fund.account_id, amount: total } ],
      participants: [ { user_id: @john.id, split_value: john.to_s }, { user_id: @alice.id, split_value: alice.to_s } ]
    })
  end

  def add_fee(amount, user_id: "", label: "ATM fee")
    post group_fund_fees_path(@group), params: { fund_fee: { label:, amount:, currency_code: "PHP", user_id:, incurred_on: Date.current.to_s } }
  end

  def net(user) = BalanceCalculator.new(@group).standing_for(user.id).positions.sum(&:net_minor)

  test "a fee on one person is theirs straight away, paid out of the fund" do
    add_fee("50", user_id: @alice.id, label: "Her card fee")

    assert_equal [ "₱1,950.00" ], @fund.cash_left.map(&:format)
    assert_equal 95_000, net(@alice)
    assert_equal "Pot: Her card fee", @fund.fund_fees.last.expense.description
  end

  test "a shared fee waits, then goes by what each person spent from the fund" do
    spend(800, 400)
    add_fee("90")

    assert_equal [ "₱710.00" ], @fund.cash_left.map(&:format)
    assert_equal [ 20_000, 60_000 ], [ net(@john), net(@alice) ], "balances wait for the fee to be shared out"

    post share_out_group_fund_fees_path(@group)
    assert_equal [ 14_000, 57_000 ], [ net(@john), net(@alice) ]
    assert_empty @fund.fund_fees.pending
    assert_equal [ "₱710.00" ], @fund.cash_left.map(&:format)

    add_fee("30")
    post share_out_group_fund_fees_path(@group)
    assert_equal [ 12_000, 56_000 ], [ net(@john), net(@alice) ], "an earlier fee doesn't count as spending"
  end

  test "with nothing spent there is nothing to share fees by" do
    add_fee("90")
    post share_out_group_fund_fees_path(@group)

    assert_equal 1, @fund.fund_fees.pending.count
    assert_match "nothing to share the fees by", flash[:alert]
  end

  test "a fee not yet shared out can be removed" do
    add_fee("90")
    delete group_fund_fee_path(@group, @fund.fund_fees.last)

    assert_empty @fund.fund_fees
  end
end
