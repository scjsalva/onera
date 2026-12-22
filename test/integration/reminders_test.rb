# frozen_string_literal: true

require "test_helper"

class RemindersTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John Salva", username: "johnrm", email: "johnrm@example.com")
    @anna = create_user(name: "Anna Cruz", username: "annarm", email: "annarm@example.com")
    @group = create_group(members: [ @john, @anna ], creator: @john)
    add_expense(group: @group, actor: @john, amount: "1000", description: "Dinner",
                payers: [ { user_id: @john.id, amount: "1000" } ], participants: [ @john, @anna ].map { { user_id: _1.id } })
  end

  def sign_in_as(user)
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: user.username, password: "password" } }
  end

  test "reminding someone who owes you shows it to them once, on the next page they open" do
    sign_in_as @john
    post reminders_path(user_id: @anna.id, group_id: @group.id), as: :json
    assert_response :success
    assert_equal "Reminder sent to Anna.", response.parsed_body["message"]
    assert_equal "payment.reminded", @anna.notifications.last.kind

    delete "/sign-out"
    sign_in_as @anna
    get groups_path
    assert_redirected_to reminders_path(return_to: groups_path)
    follow_redirect!
    assert_includes response.body, "John Salva is reminding you"
    assert_includes response.body, "₱500.00"

    get groups_path
    assert_response :success
  end

  test "you can only remind someone once a day, and only if they owe you" do
    sign_in_as @john
    post reminders_path(user_id: @anna.id, group_id: @group.id), as: :json
    post reminders_path(user_id: @anna.id, group_id: @group.id), as: :json
    assert_response :unprocessable_content
    assert_equal "You've already reminded Anna today.", response.parsed_body["message"]

    delete "/sign-out"
    sign_in_as @anna
    post reminders_path(user_id: @john.id, group_id: @group.id), as: :json
    assert_response :unprocessable_content
    assert_equal "John doesn't owe you anything in #{@group.name}.", response.parsed_body["message"]
  end

  test "a reminder paid off before it's seen isn't shown" do
    ReminderSender.call(sender: @john, recipient: @anna, group: @group)
    SettlementCreator.call(group: @group, actor: @anna, params: { payer_id: @anna.id, recipient_id: @john.id, amount: "500", currency_code: "PHP" })

    sign_in_as @anna
    get groups_path
    follow_redirect!

    assert_redirected_to groups_path
  end

  test "an across-everything reminder settles each group separately" do
    other = create_group(members: [ @john, @anna ], creator: @john, name: "Beach")
    add_expense(group: other, actor: @john, amount: "300", description: "Snacks",
                payers: [ { user_id: @john.id, amount: "300" } ], participants: [ @john, @anna ].map { { user_id: _1.id } })
    reminder = ReminderSender.call(sender: @john, recipient: @anna).reminder

    assert_equal [ [ other.id, 15_000 ], [ @group.id, 50_000 ] ].sort, reminder.debts.map { [ _1&.id, _2.minor ] }.sort

    sign_in_as @anna
    get reminders_path
    assert_includes response.body, "₱650.00"
    assert_includes response.body, "/groups/#{other.id}/settlements/new?amount=150.00"
  end
end
