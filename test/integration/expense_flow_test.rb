# frozen_string_literal: true

require "test_helper"

# The write paths as the browser actually posts them, including the nested
# index-keyed parameters Rails builds from a form.
class ExpenseFlowTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John", username: "johnflow", email: "johnflow@example.com")
    @alice = create_user(name: "Alice", username: "aliceflow", email: "aliceflow@example.com")
    @group = create_group(name: "Trip", members: [ @john, @alice ], creator: @john)
    sign_in_as @john
  end

  # A new account has no expenses and no filters, and telling them nothing
  # matched their filters is the first thing they would read.
  test "an empty list says what is actually true" do
    get expenses_path
    assert_match "No expenses yet", response.body
    refute_match "match these filters", response.body

    get expenses_path(period: "week")
    assert_match "match these filters", response.body
    assert_match "Clear filters", response.body
  end

  def sign_in_as(user)
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token,
                               user: { login: user.username, password: "password" } }
    get "/"
    patch "/email", params: { skip: "Not now" } if response.redirect?
  end

  def post_expense(**overrides)
    post "/expenses", params: { expense: {
      group_id: @group.id, description: "Dinner", amount: "900", currency_code: "PHP",
      spent_on: Date.current.to_s, split_method: "equal",
      payers: { "0" => { user_id: @john.id, amount: "900" } },
      participants: { "0" => { user_id: @john.id }, "1" => { user_id: @alice.id } }
    }.merge(overrides) }
  end

  test "a form-shaped post creates the expense" do
    assert_difference -> { Expense.count }, 1 do
      post_expense
    end

    expense = Expense.last

    assert_equal 90_000, expense.amount_minor
    assert_equal [ 45_000, 45_000 ], expense.expense_splits.pluck(:amount_minor)
  end

  test "a form-shaped post with installments writes the plan, and its edit form shows the whole of it" do
    assert_difference -> { Expense.count }, 3 do
      post_expense(installments: { terms: "3", start_on: Date.current.to_s })
    end
    plan = InstallmentPlan.last
    assert_equal 90_000, plan.expenses.sum(&:amount_minor)

    get edit_expense_path(plan.expenses.second)
    assert_response :success
    assert_match "&quot;terms&quot;:3", response.body
    assert_match "&quot;amount&quot;:&quot;900&quot;", response.body

    patch expense_path(plan.expenses.second), params: { expense: {
      group_id: @group.id, description: "Dinner", amount: "1200", currency_code: "PHP", split_method: "equal",
      payers: { "0" => { user_id: @john.id, amount: "1200" } },
      participants: { "0" => { user_id: @john.id }, "1" => { user_id: @alice.id } },
      installments: { terms: "4", start_on: Date.current.to_s }
    } }
    assert_equal [ 30_000 ] * 4, plan.expenses.reload.map(&:amount_minor)
  end

  test "fees posted with an installment plan are saved onto their month" do
    post_expense(installments: { terms: "3", start_on: Date.current.to_s,
                                 fees: { "0" => { number: "2", amount: "50", label: "Processing" } } })

    plan = InstallmentPlan.last
    assert_equal [ 30_000, 35_000, 30_000 ], plan.expenses.order(:installment_number).map(&:amount_minor)
    assert_equal "Processing", plan.fees_on(2).first[:label]
  end

  test "fees posted through the form are saved, previewed the same, and refill the edit form as typed" do
    fees = { "0" => { amount: "100", label: "Service charge" }, "1" => { amount: "20", label: "Bank fee", user_id: @alice.id } }
    post "/api/split_previews", params: { group_id: @group.id, amount: "900", currency_code: "PHP",
                                          split_method: "equal", fees:,
                                          participants: { "0" => { user_id: @john.id }, "1" => { user_id: @alice.id } } },
                                as: :json
    previewed = response.parsed_body["splits"].to_h { [ _1["user_id"], _1["minor"] ] }

    post_expense(fees:)
    expense = Expense.last
    assert_equal 102_000, expense.amount_minor
    assert_equal previewed, expense.expense_splits.to_h { [ _1.user_id, _1.amount_minor ] }

    get edit_expense_path(expense)
    assert_match "&quot;amount&quot;:&quot;900.00&quot;", response.body
    assert_match "&quot;label&quot;:&quot;Bank fee&quot;", response.body
  end

  test "nested parameters arrive as an index-keyed hash, not an array" do
    post_expense(payers: { "0" => { user_id: @john.id, amount: "500" },
                           "1" => { user_id: @alice.id, amount: "400" } })

    assert_equal 2, Expense.last.expense_payers.count
  end

  test "a mismatched payer total is refused and nothing is stored" do
    assert_no_difference -> { Expense.count } do
      post_expense(payers: { "0" => { user_id: @john.id, amount: "100" } })
    end
  end

  test "an expense with no group belongs to the person posting it" do
    post "/expenses", params: { expense: {
      group_id: "", description: "Solo lunch", amount: "250",
      currency_code: "PHP", spent_on: Date.current.to_s
    } }

    expense = Expense.last

    assert expense.personal?
    assert_equal @john, expense.owner
  end

  test "voiding leaves the record and drops it from the balances" do
    post_expense
    expense = Expense.last

    patch "/expenses/#{expense.id}/void", params: { reason: "Wrong group" }

    assert expense.reload.voided?
    assert_equal "Wrong group", expense.void_reason
    assert_equal 0, BalanceCalculator.new(@group).total_spend(php).minor
  end

  test "a voided expense can be restored" do
    post_expense
    expense = Expense.last
    patch "/expenses/#{expense.id}/void"

    patch "/expenses/#{expense.id}/restore"

    assert expense.reload.active?
  end

  test "a held expense stays listed but leaves the balances until it is released" do
    post_expense
    expense = Expense.last
    spend = BalanceCalculator.new(@group).total_spend(php).minor

    patch "/expenses/#{expense.id}/hold"

    assert expense.reload.held?
    assert_equal 0, BalanceCalculator.new(@group.reload).total_spend(php).minor
    get "/groups/#{@group.id}/expenses"
    assert_includes response.body, expense.description
    assert_includes response.body, "On hold"

    patch "/expenses/#{expense.id}/release"

    refute expense.reload.held?
    assert_equal spend, BalanceCalculator.new(@group.reload).total_spend(php).minor
  end

  test "an expense can be added on hold" do
    post_expense(hold: "1")

    assert Expense.last.held?
    assert_equal 0, BalanceCalculator.new(@group).total_spend(php).minor
  end

  test "deleting is refused - expenses are voided instead" do
    post_expense
    expense = Expense.last

    assert_no_difference -> { Expense.count } do
      delete "/expenses/#{expense.id}"
    end
  end

  test "a settlement clears what it pays" do
    post_expense

    post "/groups/#{@group.id}/settlements", params: { settlement: {
      payer_id: @alice.id, recipient_id: @john.id, amount: "450",
      currency_code: "PHP", settled_on: Date.current.to_s
    } }

    assert_equal 0, BalanceCalculator.new(@group).standing_for(@alice.id).position_in("PHP").net_minor
  end

  test "recording a payment on someone's behalf tells them, not yourself" do
    post_expense

    post "/groups/#{@group.id}/settlements", params: { settlement: {
      payer_id: @alice.id, recipient_id: @john.id, amount: "450",
      currency_code: "PHP", settled_on: Date.current.to_s
    } }

    # John recorded it and is the recipient, so he needs no telling. Alice had
    # a payment logged against her name and does.
    assert_empty @john.notifications.where("kind LIKE 'settlement%'")
    assert @alice.notifications.where(kind: "settlement.recorded").exists?
  end

  test "a settlement to yourself is refused" do
    assert_no_difference -> { Settlement.count } do
      post "/groups/#{@group.id}/settlements", params: { settlement: {
        payer_id: @john.id, recipient_id: @john.id, amount: "100",
        currency_code: "PHP", settled_on: Date.current.to_s
      } }
    end
  end

  test "a settlement of zero is refused" do
    assert_no_difference -> { Settlement.count } do
      post "/groups/#{@group.id}/settlements", params: { settlement: {
        payer_id: @alice.id, recipient_id: @john.id, amount: "0",
        currency_code: "PHP", settled_on: Date.current.to_s
      } }
    end
  end

  test "the split preview matches what saving actually stores" do
    post "/api/split_previews", params: {
      group_id: @group.id, amount: "1000", currency_code: "PHP", split_method: "shares",
      participants: { "0" => { user_id: @john.id, split_value: "2" },
                      "1" => { user_id: @alice.id, split_value: "1" } }
    }, as: :json

    previewed = response.parsed_body["splits"].map { |s| s["minor"] }

    post_expense(amount: "1000", split_method: "shares",
                 payers: { "0" => { user_id: @john.id, amount: "1000" } },
                 participants: { "0" => { user_id: @john.id, split_value: "2" },
                                 "1" => { user_id: @alice.id, split_value: "1" } })

    assert_equal previewed, Expense.last.expense_splits.pluck(:amount_minor)
  end

  test "removing someone with money in the group is refused" do
    post_expense
    membership = @group.group_memberships.find_by(user: @alice)

    assert_no_difference -> { GroupMembership.count } do
      delete "/groups/#{@group.id}/memberships/#{membership.id}"
    end
  end

  test "a group with records is archived rather than destroyed" do
    post_expense

    delete "/groups/#{@group.id}"

    assert Group.exists?(@group.id)
    assert @group.reload.archived?
  end

  test "the conversion preview matches what is saved, fees and date included" do
    on = 5.days.ago.to_date
    ExchangeRate.create!(base_currency_code: "USD", quote_currency_code: "PHP", rate_date: on, rate: 50, source: "manual")
    ExchangeRate.create!(base_currency_code: "USD", quote_currency_code: "PHP", rate_date: Date.current, rate: 60, source: "manual")
    sign_in_as @john
    form = { group_id: @group.id, amount: "100", currency_code: "USD", split_method: "equal", spent_on: on.to_s,
             participants: [ { user_id: @john.id }, { user_id: @alice.id } ], payers: [ { user_id: @john.id, amount: "100" } ],
             fees: [ { amount: "10" } ] }

    post api_split_previews_path, params: form, as: :json
    preview = response.parsed_body.dig("conversion", "amount", "minor")
    post expenses_path, params: { expense: form.merge(description: "Taxi") }

    assert_equal 550_000, preview
    assert_equal preview, Expense.find_by!(description: "Taxi").base_amount_minor
  end

  test "the preview works the rate out from what was charged, as the saved expense does" do
    ExchangeRate.create!(base_currency_code: "USD", quote_currency_code: "PHP", rate_date: Date.current, rate: 60, source: "manual")
    sign_in_as @john
    form = { group_id: @group.id, amount: "100", currency_code: "USD", split_method: "equal", spent_on: Date.current.to_s,
             participants: [ { user_id: @john.id }, { user_id: @alice.id } ], payers: [ { user_id: @john.id, amount: "100" } ],
             fees: [ { amount: "2" } ], converted_amount: "5100" }

    post api_split_previews_path, params: form, as: :json
    conversion = response.parsed_body["conversion"]
    post expenses_path, params: { expense: form.merge(description: "Taxi") }
    saved = Expense.find_by!(description: "Taxi")

    assert_equal [ 510_000, "50.0", "60.0", false ],
                 [ conversion.dig("amount", "minor"), conversion["rate"], conversion["latest_rate"], conversion["estimated"] ]
    assert_equal [ 510_000, BigDecimal("50"), "custom" ], [ saved.base_amount_minor, saved.exchange_rate, saved.rate_source ]
  end
end
