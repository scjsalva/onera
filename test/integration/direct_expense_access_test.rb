# frozen_string_literal: true

require "test_helper"

class DirectExpenseAccessTest < ActionDispatch::IntegrationTest
  setup do
    @anna = create_user(name: "Anna Cruz", username: "annada", email: "annada@example.com")
    @john = create_user(name: "John Salva", username: "johnda", email: "johnda@example.com")
    @cal = create_user(name: "Cal Tan", username: "calda", email: "calda@example.com")
    Friendship.request(from: @anna, to: @john).accept!
    @expense = ExpenseCreator.call(owner: @anna, actor: @anna, params: {
      description: "Lunch", currency_code: "PHP", amount: "600", spent_on: Date.current, split_method: "equal",
      payers: [ { user_id: @anna.id, amount: "600" } ], participants: [ { user_id: @anna.id }, { user_id: @john.id } ]
    }).expense
  end

  def sign_in_as(user)
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: user.username, password: "password" } }
  end

  test "someone on an expense a friend added can see it, list it and edit it" do
    sign_in_as @john

    get expense_path(@expense)
    assert_response :success
    assert_includes response.body, "Lunch"

    get expenses_path
    assert_includes response.body, "Lunch"

    patch expense_path(@expense), params: { expense: {
      description: "Lunch for two", currency_code: "PHP", amount: "800", spent_on: Date.current.to_s, split_method: "equal",
      payers: [ { user_id: @anna.id, amount: "800" } ], participants: [ { user_id: @anna.id }, { user_id: @john.id } ]
    } }
    assert_redirected_to expense_path(@expense)
    assert_equal [ "Lunch for two", 80_000, @anna.id ], @expense.reload.values_at(:description, :amount_minor, :owner_id)
  end

  test "someone not on it still can't open it" do
    sign_in_as @cal

    get expense_path(@expense)

    assert_redirected_to root_path
  end

  test "what you owe carries no plus sign" do
    sign_in_as @john

    get balances_path

    refute_match(/<animated-money[^>]*sign=""/, response.body)
  end
end
