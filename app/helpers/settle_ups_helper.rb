# frozen_string_literal: true

module SettleUpsHelper
  # Everything the one-currency settle-up shows, from the server's own figures.
  # Also served as JSON so a typed rate can re-run it.
  def consolidated_json(calculator, consolidation, group)
    target = consolidation.target_currency
    pending = RateLocker.pending_for(group, target_currency: target).map { _1.currency.code }
    {
      estimated: consolidation.estimated?,
      missing_rates: consolidation.missing_rates.map(&:code),
      target: CurrencyPresenter.new(consolidation.target_currency).as_json,
      lines: consolidation.lines.map do |line|
        { currency: CurrencyPresenter.new(line.currency).as_json,
          rate: line.rate&.round(6)&.to_s("F"), locked: line.locked?, needs_rate: pending.include?(line.currency.code),
          source: MoneyAmount.new(line.source_total_minor, line.currency).format,
          converted: line.converted_minor && MoneyAmount.new(line.converted_minor, consolidation.target_currency).format }
      end,
      review: RateLocker.review(group, target_currency: target, rates: consolidation.rates).map do |row|
        expense = row.expense
        { id: expense.id, description: expense.description, path: expense_path(expense),
          date: expense.spent_on.strftime("%-d %b"), source: expense.amount.format, custom: row.custom?,
          rate: row.rate&.round(6)&.to_s("F"),
          converted: row.converted_minor && MoneyAmount.new(row.converted_minor, target).format }
      end,
      transfers: consolidation.suggested_transfers.map { |debt| debt_json(debt) },
      breakdown: settle_breakdown(calculator, consolidation)
    }
  end

  # What each person's one-currency balance is made of: who they owe or are
  # owed in each currency, that currency's total converted, and any rounding,
  # so the lines add up exactly to the balance the payments clear.
  def settle_breakdown(calculator, consolidation)
    pairs = Hash.new { |hash, key| hash[key] = {} }
    consolidation.source_currencies.each do |currency|
      pairs_by_person(calculator, currency).each { |user_id, rows| pairs[user_id][currency] = rows }
    end

    target = consolidation.target_currency
    consolidation.entries.reject(&:settled?).to_h do |entry|
      lines = pairs[entry.user.id].map do |currency, rows|
        minor = consolidation.net_minor(entry.user.id, currency.code)
        { currency: currency.code, minor:, converted: MoneyAmount.new(minor, target).format(sign: true),
          pairs: pairs_json(rows, currency) }
      end
      rounding = entry.net_minor - lines.sum { it[:minor] }

      [ entry.user.id, { lines:, total: entry.net.format(sign: true),
                         rounding: rounding.zero? ? nil : MoneyAmount.new(rounding, target).format(sign: true) } ]
    end
  end

  # Within one currency: who each person owes or is owed, from the real
  # pairwise debts behind the suggested payments.
  def currency_breakdown(calculator, currency)
    pairs_by_person(calculator, currency).transform_values do |rows|
      { pairs: pairs_json(rows, currency), total: MoneyAmount.new(rows.sum(&:last), currency).format(sign: true) }
    end
  end

  private

  # { user_id => [[other_user, signed_minor]] }, negative where they owe.
  def pairs_by_person(calculator, currency)
    calculator.pairwise_debts(currency).each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |debt, memo|
      memo[debt.from_user.id] << [ debt.to_user, -debt.amount_minor ]
      memo[debt.to_user.id] << [ debt.from_user, debt.amount_minor ]
    end
  end

  def pairs_json(rows, currency)
    rows.map { |other, minor| { name: other.name.split.first, owes: minor.negative?, formatted: MoneyAmount.new(minor.abs, currency).format } }
  end
end
