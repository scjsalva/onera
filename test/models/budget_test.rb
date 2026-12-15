# frozen_string_literal: true

require "test_helper"

class BudgetTest < ActiveSupport::TestCase
  setup { @john = create_user(name: "John", username: "johnbudget") }

  def budget(**attributes) = Budget.new(name: "Food", owner: @john, currency_code: "PHP", starts_on: Date.new(2026, 1, 31), **attributes)

  test "a one-time budget is a single period, open-ended without an end" do
    assert_equal Date.new(2026, 1, 31)..Date.new(2026, 2, 10), budget(ends_on: Date.new(2026, 2, 10)).period_for(Date.new(2026, 2, 1))
    assert_equal Date.new(2026, 1, 31)..nil, budget.period_for(Date.new(2027, 5, 1))
    assert_nil budget.period_for(Date.new(2026, 1, 30))
    assert_nil budget(ends_on: Date.new(2026, 2, 10)).period_for(Date.new(2026, 2, 11))
  end

  test "a repeating budget starts again every so many days, weeks, months or years" do
    monthly = budget(repeat_unit: "month")
    assert_equal Date.new(2026, 1, 31)..Date.new(2026, 2, 27), monthly.period_for(Date.new(2026, 2, 27))
    assert_equal Date.new(2026, 2, 28)..Date.new(2026, 3, 30), monthly.period_for(Date.new(2026, 3, 1))
    assert_equal Date.new(2026, 12, 31)..Date.new(2027, 1, 30), monthly.period_for(Date.new(2027, 1, 1))

    fortnightly = budget(repeat_unit: "week", repeat_every: 2)
    assert_equal Date.new(2026, 2, 14)..Date.new(2026, 2, 27), fortnightly.period_for(Date.new(2026, 2, 20))

    assert_equal Date.new(2026, 2, 3)..Date.new(2026, 2, 5), budget(repeat_unit: "day", repeat_every: 3).period_for(Date.new(2026, 2, 4))
    assert_equal Date.new(2027, 1, 31)..Date.new(2028, 1, 30), budget(repeat_unit: "year").period_for(Date.new(2027, 6, 1))
    assert_equal Date.new(2026, 2, 28)..Date.new(2026, 3, 15),
                 budget(repeat_unit: "month", ends_on: Date.new(2026, 3, 15)).period_for(Date.new(2026, 3, 10))
  end

  test "a budget belongs to a person or a group, not both, and ends on or after it starts" do
    group = create_group(members: [ @john ])
    both = budget(group:, ends_on: Date.new(2026, 1, 1))
    refute both.valid?
    assert both.errors.added?(:base, "A budget belongs to a person or to a group")
    assert both.errors.added?(:ends_on, "can't be before the first day")
    assert budget(owner: nil, group:).valid?
  end
end
