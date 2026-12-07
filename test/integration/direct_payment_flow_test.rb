# frozen_string_literal: true

require "test_helper"

class DirectPaymentFlowTest < ActionDispatch::IntegrationTest
  setup do
    @ann = create_user(name: "Ann", username: "annpay", email: "annpay@example.com")
    @ben = create_user(name: "Ben", username: "benpay", email: "benpay@example.com")
    @cal = create_user(name: "Cal", username: "calpay", email: "calpay@example.com")
    Friendship.request(from: @ann, to: @ben).accept!
    Friendship.request(from: @ben, to: @cal).accept!
    ExpenseCreator.call(owner: @ann, actor: @ann, params: {
      description: "Taxi", currency_code: "PHP", amount: "600", spent_on: Date.new(2026, 11, 5), split_method: "equal",
      payers: [ { user_id: @ann.id, amount: "600" } ], participants: [ { user_id: @ann.id }, { user_id: @ben.id } ]
    })
    sign_in_as @ben
  end

  def sign_in_as(user)
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: user.username, password: "password" } }
    get "/"
    patch "/email", params: { skip: "Not now" } if response.redirect?
  end

  test "a payment between friends is recorded with the dates it covers, and clears the debt" do
    get settlements_path
    assert_response :success
    assert_match "Still to settle", response.body

    get new_settlement_path(payer_id: @ben.id, recipient_id: @ann.id, amount: "300.00", currency_code: "PHP")
    assert_response :success

    post settlements_path, params: { settlement: {
      payer_id: @ben.id, recipient_id: @ann.id, amount: "300", currency_code: "PHP",
      settled_on: Date.current.to_s, covers_from: "2026-11-01", covers_to: "2026-11-30"
    } }
    payment = Settlement.direct.last
    assert_redirected_to settlement_path(payment)

    assert_equal Date.new(2026, 11, 1)..Date.new(2026, 11, 30), payment.covered_dates
    assert_empty DirectLedger.new(@ben).debts_for_me

    follow_redirect!
    assert_match "1–30 Nov 2026", response.body

    get settlements_path
    assert_match "for 1–30 Nov 2026", response.body
  end

  test "works out what is owed for a range" do
    get "/api/range_dues", params: { payer_id: @ben.id, recipient_id: @ann.id, currency_code: "PHP",
                                      covers_from: "2026-11-01", covers_to: "2026-11-30" }
    assert_equal "300.00", response.parsed_body.dig("amount", "input")

    get "/api/range_dues", params: { payer_id: @ann.id, recipient_id: @cal.id, currency_code: "PHP",
                                     covers_from: "2026-11-01", covers_to: "2026-11-30" }
    assert_response :not_found
  end

  test "a payment between two other people is refused" do
    assert_no_difference -> { Settlement.count } do
      post settlements_path, params: { settlement: {
        payer_id: @cal.id, recipient_id: @ann.id, amount: "10", currency_code: "PHP", settled_on: Date.current.to_s
      } }
    end
  end

  test "covered dates that end before they start are refused" do
    assert_no_difference -> { Settlement.count } do
      post settlements_path, params: { settlement: {
        payer_id: @ben.id, recipient_id: @ann.id, amount: "10", currency_code: "PHP", settled_on: Date.current.to_s,
        covers_from: "2026-11-30", covers_to: "2026-11-01"
      } }
    end
  end

  test "someone else's direct payment cannot be opened" do
    payment = SettlementCreator.call(group: nil, actor: @ann, params: {
      payer_id: @ann.id, recipient_id: @ben.id, amount: "5", currency_code: "PHP", settled_on: Date.current
    }).settlement
    delete "/sign-out"
    sign_in_as @cal

    get edit_settlement_path(payment)
    assert_response :redirect
  end
end
