# frozen_string_literal: true

require "test_helper"

class ReceiptsTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John Salva", username: "johnrp", email: "johnrp@example.com")
    @anna = create_user(name: "Anna Cruz", username: "annarp", email: "annarp@example.com")
    @group = create_group(members: [ @john, @anna ], creator: @john)
    add_expense(group: @group, actor: @john, amount: "900", description: "Dinner",
                payers: [ { user_id: @john.id, amount: "900" } ], participants: [ @john, @anna ].map { { user_id: _1.id } })
    sign_in_as @john
  end

  def sign_in_as(user)
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: user.username, password: "password" } }
  end

  test "a group receipt lists what they owe for and the total" do
    get group_receipt_path(@group, @anna)

    assert_response :success
    assert_includes response.body, "Anna owes you"
    assert_includes response.body, "Dinner"
    assert_includes response.body, "₱450.00"
  end

  test "the receipt across everything is reachable for people you share a group with" do
    get receipt_path(@anna)

    assert_response :success
    assert_includes response.body, "Dinner"
  end

  test "a stranger's receipt is not shown" do
    stranger = create_user(name: "Stranger", username: "strangerrp", email: "strangerrp@example.com")

    get receipt_path(stranger)

    assert_redirected_to root_path
  end

  test "the receipt comes as a breakdown for the people list" do
    get receipt_path(@anna, format: :json)

    body = response.parsed_body
    assert_equal "Anna owes you", body["title"]
    assert_equal [ "Dinner" ], body["sections"].first["lines"].map { _1["label"] }
    assert_equal "₱450.00", body.dig("total", "amount")
  end
end
