# frozen_string_literal: true

module BudgetsHelper
  REPEAT_OPTIONS = [ [ "Doesn't repeat", "" ], [ "Every day", "day" ], [ "Every week", "week" ],
                     [ "Every month", "month" ], [ "Every year", "year" ] ].freeze

  # "Every 2 weeks", "Monthly"-style wording for a budget's rhythm.
  def budget_rhythm(budget)
    return "One-time" unless budget.repeats?
    return "Every #{budget.repeat_unit}" if budget.repeat_every == 1

    "Every #{budget.repeat_every} #{budget.repeat_unit.pluralize}"
  end

  def budget_period_label(period)
    return "Not running now" if period.nil?
    return "From #{period.begin.strftime('%-d %b %Y')}" if period.end.nil?

    "#{period.begin.strftime('%-d %b')} – #{period.end.strftime('%-d %b %Y')}"
  end

  def budget_bar_class(standing)
    return "bg-negative-500" if standing.over?

    standing.used_ratio >= 0.8 ? "bg-sand-500" : "bg-brand-500"
  end
end
