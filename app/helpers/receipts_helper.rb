# frozen_string_literal: true

module ReceiptsHelper
  # A receipt in the shape the breakdown sheet draws.
  def receipt_breakdown_json(receipt, group)
    first = receipt.other.name.split.first
    owes_you = receipt.total_minor >= 0
    money = ->(minor) { MoneyAmount.new(minor, receipt.currency).format }
    charges, deductions = owes_you ? [ receipt.charges, receipt.deductions ] : [ receipt.deductions, receipt.charges ]
    line_json = lambda do |line|
      { label: line.description, amount: money.(line.minor), estimated: line.estimated?,
        sub: [ line.date.strftime("%-d %b"), (line.place unless group) ].compact.join(" · ") }
    end

    {
      title: owes_you ? "#{first} owes you" : "You owe #{first}",
      subtitle: group ? group.name : "Every group you share, and just the two of you",
      sections: [ [ "Charges", charges ], [ "Deductions", deductions ] ].reject { _2.empty? }.map do |heading, lines|
        { heading:, lines: lines.map(&line_json), subtotal: money.(lines.sum(&:minor)) }
      end,
      total: { label: "Total", amount: money.(receipt.total_minor.abs) },
      notes: [
        ("Amounts marked est. are at today's rate. They're fixed once the expense is converted." if receipt.estimated?),
        ("Leaves out what's in #{receipt.missing.to_a.sort.to_sentence} — no #{receipt.currency.code} rate on file yet." if receipt.missing.any?)
      ].compact,
      link: { href: group ? group_receipt_path(group, receipt.other) : receipt_path(receipt.other), label: "Open receipt" },
      remind: ({ url: reminders_path(user_id: receipt.other.id, group_id: group&.id), label: "Remind #{first}" } if receipt.total_minor.positive?)
    }
  end
end
