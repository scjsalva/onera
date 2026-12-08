# frozen_string_literal: true

require "test_helper"

class SharedFundTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John", username: "johnfund", email: "johnfund@example.com")
    @alice = create_user(name: "Alice", username: "alicefund", email: "alicefund@example.com")
    @group = create_group(name: "Thailand", members: [ @john, @alice ], creator: @john)
    sign_in_as @john
    post group_fund_path(@group), params: { fund: { name: "Thailand fund", holder_id: @alice.id } }
    @fund = @group.reload.fund
  end

  def sign_in_as(user)
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: user.username, password: "password" } }
  end

  def pay_in(user, amount)
    post group_settlements_path(@group), params: { settlement: {
      payer_id: user.id, recipient_id: @fund.account_id, amount:, currency_code: "PHP", settled_on: Date.current.to_s
    } }
  end

  def spend(amount, participants, **extra)
    post "/expenses", params: { expense: {
      group_id: @group.id, description: "Street food", amount:, currency_code: "PHP",
      spent_on: Date.current.to_s, split_method: "fixed",
      payers: { "0" => { user_id: @fund.account_id, amount: } },
      participants: participants.each_with_index.to_h { |(user, value), i| [ i.to_s, { user_id: user.id, split_value: value } ] }
    }.merge(extra) }
  end

  test "the fund is in the ledger but never one of the people" do
    account = @fund.account
    assert account.fund_account?
    assert_equal "Thailand fund", @fund.name
    assert_equal @alice, @fund.holder
    assert_includes @group.group_memberships.pluck(:user_id), account.id
    assert_not_includes @group.users, account
    assert_nil User.find_for_database_authentication(login: account.username)

    get group_memberships_path(@group, format: :json)
    assert_equal [ @alice.id, @john.id ].sort, response.parsed_body["members"].map { _1["id"] }.sort
    assert_equal account.id, response.parsed_body["fund"]["id"]
  end

  test "each person's leftover is what they put in less what they spent" do
    pay_in(@john, "1000")
    pay_in(@alice, "1000")
    spend("1200", [ [ @john, "800" ], [ @alice, "400" ] ])

    calculator = BalanceCalculator.new(@group)
    assert_equal [ "₱800.00" ], @fund.cash_left(calculator).map(&:format)
    net = ->(user) { calculator.standing_for(user.id).positions.sum(&:net_minor) }
    assert_equal [ 20_000, 60_000, -80_000 ], [ net.(@john), net.(@alice), net.(@fund.account) ]

    php = @group.base_currency
    transfers = calculator.simplified_debts(php).map { [ _1.from_user.name, _1.to_user.name, _1.amount_minor ] }
    assert_equal [ [ "Thailand fund", "Alice", 60_000 ], [ "Thailand fund", "John", 20_000 ] ], transfers
  end

  test "the fund can pay but can't share in an expense" do
    assert_no_difference -> { Expense.count } do
      spend("100", [ [ @john, "50" ], [ @fund.account, "50" ] ])
    end
  end

  test "the holder has to be one of the people" do
    patch group_fund_path(@group), params: { fund: { name: "Pot", holder_id: @fund.account_id } }
    assert_equal @alice, @fund.reload.holder
    assert_equal "Pot", @fund.name
  end
end
