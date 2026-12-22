# frozen_string_literal: true

require "test_helper"

class ChartLinksTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John Salva", username: "johncl", email: "johncl@example.com")
    @anna = create_user(name: "Anna Cruz", username: "annacl", email: "annacl@example.com")
    @group = create_group(members: [ @john, @anna ], creator: @john)
    @food = Category.find_or_create_by!(name: "Food")
    add_expense(group: @group, actor: @john, amount: "900", description: "Dinner", category_id: @food.id,
                payers: [ { user_id: @john.id, amount: "900" } ], participants: [ @john, @anna ].map { { user_id: _1.id } })
    add_expense(group: @group, actor: @john, amount: "100", description: "Taxi",
                payers: [ { user_id: @john.id, amount: "100" } ], participants: [ @john, @anna ].map { { user_id: _1.id } })
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: "johncl", password: "password" } }
  end

  test "a category bar opens the expenses in it, adding up to the bar" do
    get insights_path
    assert_includes response.body, "category_id=#{@food.id}"

    get expenses_path(category_id: @food.id)

    assert_includes response.body, "Dinner"
    refute_includes response.body, "Taxi"
    assert_includes response.body, "These add up to"
    assert_includes response.body, "₱900.00"
  end

  test "a group budget's lists add up what the budget counts" do
    budget = Budget.create!(group: @group, name: @group.name, currency_code: "PHP", starts_on: Date.current.beginning_of_month)
    BudgetMember.create!(budget:, user: @john, limit_minor: 100_000)
    BudgetMember.create!(budget:, user: @anna, limit_minor: 100_000)

    get expenses_for_group_path(@group, budget_id: budget.id, category_id: @food.id)

    assert_includes response.body, "Counted in"
    assert_includes response.body, "₱900.00"
  end

  test "someone else's budget is ignored as a filter" do
    stranger = create_user(name: "Stranger", username: "strangercl", email: "strangercl@example.com")
    budget = Budget.create!(owner: stranger, name: "Secret", currency_code: "PHP", starts_on: Date.current.beginning_of_month)

    get expenses_path(budget_id: budget.id)

    refute_includes response.body, "Secret"
    assert_includes response.body, "Dinner"
  end

  test "the uncategorised bar opens the expenses with no category" do
    get expenses_path(category_id: "none")

    assert_includes response.body, "Taxi"
    refute_includes response.body, "Dinner"
  end
end
