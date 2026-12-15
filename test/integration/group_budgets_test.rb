# frozen_string_literal: true

require "test_helper"

class GroupBudgetsTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John", username: "johngb", email: "johngb@example.com")
    @alice = create_user(name: "Alice", username: "alicegb", email: "alicegb@example.com")
    @group = create_group(name: "Singapore", members: [ @john, @alice ], creator: @john)
  end

  def sign_in_as(user)
    delete "/sign-out"
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: user.username, password: "password" } }
    get "/"
  end

  def split(amount, **params)
    add_expense(group: @group, actor: @john, amount:, payers: [ { user_id: @john.id, amount: } ],
                participants: [ @john, @alice ].map { |u| { user_id: u.id } }, **params)
  end

  test "the group sets up a budget, each person sets their own amount, and everyone sees everyone" do
    sign_in_as @john
    get group_path(@group)
    assert_match "Set up a budget", response.body
    post group_budget_path(@group), params: { budget: { name: "Trip", currency_code: "PHP", starts_on: Date.current, repeat_unit: "", repeat_every: "1" } }
    assert_redirected_to group_budget_path(@group)
    patch amount_group_budget_path(@group), params: { limit: "30,000" }

    sign_in_as @alice
    patch amount_group_budget_path(@group), params: { limit: "50000" }
    split("1000")
    tickets = split("8000")

    patch budget_exclusion_expense_path(tickets)
    assert tickets.reload.budget_excluded?

    get group_budget_path(@group)
    assert_match "₱49,500.00", response.body
    assert_match "John", response.body
    assert_match "₱29,500.00 left", response.body

    patch amount_group_budget_path(@group), params: { limit: "" }
    assert_equal [ @john.id ], @group.budget.budget_members.pluck(:user_id)
  end

  test "the expense form shows the group's budget alongside personal ones" do
    budget = Budget.create!(name: "Trip", group: @group, currency_code: "PHP", starts_on: Date.current)
    budget.budget_members.create!(user: @john, limit_minor: 50_000)
    sign_in_as @john

    post api_split_previews_path, params: { group_id: @group.id, amount: "1200", currency_code: "PHP", split_method: "equal", spent_on: Date.current,
                                            participants: [ @john, @alice ].map { |u| { user_id: u.id } }, budgets: 1 }, as: :json
    row = response.parsed_body["budgets"].sole
    assert row["group"]
    assert_equal(-10_000, row.dig("after", "minor"))
  end

  test "an archived group's budget can be read but not changed" do
    Budget.create!(name: "Trip", group: @group, currency_code: "PHP", starts_on: Date.current)
    @group.update!(archived_at: Time.current)
    sign_in_as @john

    get group_budget_path(@group)
    assert_response :success
    patch amount_group_budget_path(@group), params: { limit: "100" }
    assert_empty BudgetMember.all
  end
end
