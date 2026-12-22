# frozen_string_literal: true

# How a figure on screen was worked out, in the shape the breakdown sheet draws.
module BreakdownsHelper
  def balance_breakdown_json(dashboard)
    money = ->(minor) { MoneyAmount.new(minor, dashboard.display_currency).format }
    owed, owing = dashboard.counterparties.partition(&:owed?)
    sections = [ [ "Owed to you", owed ], [ "You owe", owing.select(&:owing?) ] ].reject { _2.empty? }.map do |heading, people|
      { heading:, lines: people.map { { label: it.user.name, amount: money.(it.net_minor.abs) } },
        subtotal: money.(people.sum { it.net_minor.abs }) }
    end
    net = dashboard.net_balance

    {
      title: "Your balance",
      subtitle: "Netted per person, across every group and outside them",
      sections:,
      total: { label: net.negative? ? "You owe overall" : (net.positive? ? "You're owed overall" : "You're all square"), amount: net.abs.format },
      notes: [
        ("Some of this is in other currencies, at today's estimated rate until it's converted." if dashboard.estimated?),
        unconvertible_note(dashboard.unconvertible, dashboard.display_currency)
      ].compact
    }
  end

  def place_breakdown_json(title, rows, total, dashboard)
    lines = rows.map { |name, amount| { label: name, amount: amount.format } }
    rounding = total.minor - rows.sum { it.last.minor }
    lines << { label: "Rounding", amount: MoneyAmount.new(rounding, total.currency).format } unless rounding.zero?

    {
      title:,
      subtitle: "Every group you're in, and outside groups",
      sections: [ { lines: } ],
      total: { label: "Total", amount: total.format },
      notes: [
        ("Some of this is in other currencies, at today's estimated rate until it's converted." if dashboard.spending_estimated?),
        unconvertible_note(dashboard.unconvertible, dashboard.display_currency)
      ].compact
    }
  end

  def budget_breakdown_json(spend, standing)
    currency = spend.budget.currency
    money = ->(minor) { MoneyAmount.new(minor, currency).format }
    shares = spend.counted_for(standing.user).sort_by { |split, _| split.expense.spent_on }

    {
      title: standing.over? ? "Over budget" : "Left to spend",
      subtitle: [ spend.budget.name, budget_period_label(spend.period) ].join(" · "),
      sections: [
        ({ heading: "Spent · your share",
           lines: shares.map { |split, minor| { label: split.expense.description, sub: split.expense.spent_on.strftime("%-d %b"), amount: money.(minor) } },
           subtotal: money.(standing.spent_minor) } if shares.any?),
        { lines: [ { label: "Budget", amount: standing.limit.format }, { label: "Less spent", amount: money.(-standing.spent_minor) } ] }
      ].compact,
      total: { label: standing.over? ? "Over by" : "Left", amount: standing.left.abs.format },
      notes: [
        ("#{standing.coming_up.format} more is coming up, held or not due yet. It isn't counted until it is." if standing.coming_up_minor.positive?),
        ("Left out until there's a rate: #{spend.unconvertible.to_a.sort.join(', ')}." if spend.unconvertible.any?)
      ].compact
    }
  end

  private

  def unconvertible_note(codes, currency)
    "Leaves out what's in #{codes.to_a.sort.to_sentence} — no #{currency.code} rate on file yet." if codes.any?
  end
end
