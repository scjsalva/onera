# frozen_string_literal: true

require "test_helper"

class BreakdownsHelperTest < ActionView::TestCase
  include BudgetsHelper
  setup do
    @john = create_user(name: "John Salva", username: "johnbh", email: "johnbh@example.com")
    @anna = create_user(name: "Anna Cruz", username: "annabh", email: "annabh@example.com")
    @cal = create_user(name: "Cal Tan", username: "calbh", email: "calbh@example.com")
    @group = create_group(members: [ @john, @anna, @cal ], creator: @john)
    add_expense(group: @group, actor: @john, amount: "900", description: "Dinner",
                payers: [ { user_id: @john.id, amount: "900" } ], participants: [ @john, @anna, @cal ].map { { user_id: _1.id } })
    add_expense(group: @group, actor: @cal, amount: "1000", description: "Taxi",
                payers: [ { user_id: @cal.id, amount: "1000" } ], participants: [ @john, @cal ].map { { user_id: _1.id } })
    @dashboard = DashboardCalculator.new(@john)
  end

  test "the balance breakdown lists each person and adds up to the net" do
    json = balance_breakdown_json(@dashboard)

    assert_equal [ [ "Owed to you", [ [ "Anna Cruz", "₱300.00" ] ], "₱300.00" ], [ "You owe", [ [ "Cal Tan", "₱200.00" ] ], "₱200.00" ] ],
                 json[:sections].map { [ _1[:heading], _1[:lines].map { |l| [ l[:label], l[:amount] ] }, _1[:subtotal] ] }
    assert_equal [ "You're owed overall", "₱100.00" ], json[:total].values_at(:label, :amount)
  end

  test "a place breakdown's lines add up to the figure" do
    json = place_breakdown_json("Your share", @dashboard.share_by_place, @dashboard.total_share, @dashboard)

    assert_equal [ [ @group.name, "₱800.00" ] ], json[:sections].first[:lines].map { [ _1[:label], _1[:amount] ] }
    assert_equal "₱800.00", json[:total][:amount]
  end

  test "a budget breakdown lists your shares, then the budget less what's spent" do
    budget = Budget.create!(group: @group, name: @group.name, currency_code: "PHP", starts_on: Date.current.beginning_of_month)
    BudgetMember.create!(budget:, user: @john, limit_minor: 100_000)
    spend = BudgetSpend.new(budget)

    json = budget_breakdown_json(spend, spend.standing_for(@john))

    assert_equal [ "Dinner", "Taxi" ], json[:sections].first[:lines].map { _1[:label] }.sort
    assert_equal "₱800.00", json[:sections].first[:subtotal]
    assert_equal [ "Left", "₱200.00" ], json[:total].values_at(:label, :amount)
  end
end
