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

  def budget_period_label(period, today = Date.current)
    return "From #{period.begin.strftime('%-d %b %Y')}" if period.end.nil?

    span = "#{period.begin.strftime('%-d %b')} – #{period.end.strftime('%-d %b %Y')}"
    return "Ended · #{span}" if period.end < today
    return "Starts · #{span}" if period.begin > today

    span
  end

  def budget_bar_class(standing)
    return "bg-negative-600" if standing.over?

    standing.used_ratio >= 0.8 ? "bg-sand-400" : "bg-brand-500"
  end
end
