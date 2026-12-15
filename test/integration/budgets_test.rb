# frozen_string_literal: true

require "test_helper"

class BudgetsTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John", username: "johnbudgets", email: "john@example.com")
    @alice = create_user(name: "Alice", username: "alicebudgets", email: "alice@example.com")
    @group = create_group(members: [ @john, @alice ], creator: @john)
  end

  def sign_in_as(user)
    delete "/sign-out"
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: user.username, password: "password" } }
    get "/"
  end

  test "someone sets up a budget, tags their share into it and sees what is left" do
    sign_in_as @john
    post budgets_path, params: { budget: { name: "Food", limit: "1,000", currency_code: "PHP", starts_on: Date.current, repeat_unit: "month", repeat_every: "1" } }
    budget = @john.budgets.sole
    assert_redirected_to budget_path(budget)
    assert_equal 100_000, budget.member_for(@john).limit_minor

    expense = add_expense(group: @group, actor: @john, amount: "600", payers: [ { user_id: @john.id, amount: "600" } ],
                          participants: [ @john, @alice ].map { |u| { user_id: u.id } })
    get expense_path(expense)
    assert_match "Your budgets", response.body
    patch budgets_expense_path(expense), params: { budget_ids: [ "", budget.id ] }
    assert_equal [ budget.id ], BudgetTag.where(expense:, user: @john).pluck(:budget_id)

    get budget_path(budget)
    assert_match "₱700.00", response.body
    get root_path
    assert_match "Food", response.body

    patch budgets_expense_path(expense), params: { budget_ids: [ "" ] }
    assert_empty BudgetTag.where(expense:)
  end

  test "a budget is only its owner's" do
    budget = Budget.create!(name: "Food", owner: @john, currency_code: "PHP", starts_on: Date.current)
    budget.budget_members.create!(user: @john, limit_minor: 100)
    sign_in_as @alice

    get budget_path(budget)
    assert_redirected_to root_path
    expense = add_expense(group: @group, actor: @alice, amount: "100", payers: [ { user_id: @alice.id, amount: "100" } ],
                          participants: [ @alice ].map { |u| { user_id: u.id } })
    patch budgets_expense_path(expense), params: { budget_ids: [ budget.id ] }
    assert_empty BudgetTag.all
  end

  test "a budget needs an amount" do
    sign_in_as @john
    post budgets_path, params: { budget: { name: "Food", limit: "", currency_code: "PHP", starts_on: Date.current, repeat_unit: "", repeat_every: "1" } }
    assert_response :unprocessable_content
    assert_empty Budget.all
  end

  test "the expense form shows what each budget has left after your share, and tags it on save" do
    budget = Budget.create!(name: "Food", owner: @john, currency_code: "PHP", starts_on: Date.current)
    budget.budget_members.create!(user: @john, limit_minor: 50_000)
    sign_in_as @john

    post api_split_previews_path, params: { group_id: @group.id, amount: "800", currency_code: "PHP", split_method: "equal", spent_on: Date.current,
                                            participants: [ @john, @alice ].map { |u| { user_id: u.id } }, budgets: 1 }, as: :json
    preview = response.parsed_body["budgets"].sole
    assert_equal [ 50_000, 10_000, false ], [ preview.dig("left", "minor"), preview.dig("after", "minor"), preview["over"] ]

    post api_split_previews_path, params: { amount: "900", currency_code: "PHP", spent_on: Date.current, budgets: 1 }, as: :json
    assert response.parsed_body["budgets"].sole["over"]

    post expenses_path, params: { expense: { group_id: @group.id, description: "Dinner", amount: "800", currency_code: "PHP",
                                             spent_on: Date.current, split_method: "equal", budget_ids: [ "", budget.id ],
                                             payers: [ { user_id: @john.id, amount: "800" } ],
                                             participants: [ @john, @alice ].map { |u| { user_id: u.id } } } }
    assert_equal [ @john.id ], BudgetTag.where(budget:).pluck(:user_id)
  end
end
