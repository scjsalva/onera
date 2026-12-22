# frozen_string_literal: true

# Restates a group's per-currency balances in a single currency.
#
# This is what the "settle everything in one currency" option is built on.
# Each expense is converted once, at its own rate: one already converted keeps
# the figures it was converted to, one with a rate of its own uses that, and
# the rest use the latest rate for their currency - which makes the result an
# estimate until RateLocker writes those down, and #estimated? says so.
#
# Every expense is converted whole and then shared out to the minor unit, so
# what was paid and what was owed still match exactly in the one currency.
class Consolidation
  Line = Struct.new(:currency, :rate, :locked, :source_total_minor, :converted_minor, keyword_init: true) do
    def locked? = locked
    def source_total(currency_override = nil) = MoneyAmount.new(source_total_minor, currency_override || currency)
  end

  Entry = Struct.new(:user, :currency, :net_minor, keyword_init: true) do
    def net = MoneyAmount.new(net_minor, currency)
    def owed? = net_minor.positive?
    def owing? = net_minor.negative?
    def settled? = net_minor.zero?
  end

  # expenses / settlements: the group's counted expenses (payers and splits
  # loaded) and active settlements, when the caller has them for many groups.
  def initialize(group:, calculator:, target_currency:, rates: {}, expenses: nil, settlements: nil)
    @group = group
    @expenses = expenses
    @settlements = settlements
    @calculator = calculator
    @target_currency = target_currency
    @rates = rates.to_h.transform_keys(&:to_s).transform_values(&:presence).compact
  end

  attr_reader :target_currency, :rates

  def source_currencies
    @source_currencies ||= calculator.currencies.select { |currency| calculator.active_in?(currency.code) }
  end

  def rate_for(currency)
    return BigDecimal(1) if currency.code == target_currency.code

    (@rate_for ||= {}).fetch(currency.code) do
      override = @rates[currency.code]
      @rate_for[currency.code] = if override.present?
        BigDecimal(override.to_s)
      else
        Withdrawal.rate_for(group, currency, target_currency) || provider_rate(currency) || locked_rate_for(currency)
      end
    end
  end

  # The currencies the group has spent in that nobody can convert yet: no rate
  # on file, none locked, and none typed in. A fresh database has no rates at
  # all, so this is the ordinary state on day one rather than an exotic one.
  def missing_rates
    @missing_rates ||= source_currencies.select { |currency| ledger[:unconverted].include?(currency.code) }
  end

  def convertible? = missing_rates.empty?

  # Every expense in the currency is converted into the target for good.
  def locked?(currency)
    return true if currency.code == target_currency.code
    return @locked[currency.code] if @locked&.key?(currency.code)

    expenses = group.expenses.active.unheld.where(currency_code: currency.code)
    (@locked ||= {})[currency.code] = expenses.exists? &&
      expenses.where.not(base_currency_code: target_currency.code).or(expenses.where(rate_locked_at: nil)).none?
  end

  def estimated? = ledger[:estimated]

  def lines
    @lines ||= source_currencies.map do |currency|
      Line.new(
        currency:,
        rate: rate_for(currency),
        locked: locked?(currency),
        source_total_minor: calculator.total_spend(currency).minor,
        converted_minor: missing_rates.include?(currency) ? nil : ledger[:totals][currency.code]
      )
    end
  end

  # One entry per member: their whole position in the group, in one currency.
  # Nothing is consolidated until every currency has a rate. Half a conversion
  # is not an estimate, it is a wrong number.
  def entries
    return @entries ||= [] unless convertible?

    @entries ||= begin
      raw = calculator.standings.to_h do |standing|
        [ standing.user, source_currencies.sum { |currency| net_minor(standing.user.id, currency.code) } ]
      end

      balanced(raw).map { |user, net| Entry.new(user:, currency: target_currency, net_minor: net) }
    end
  end

  def entry_for(user_id) = entries.detect { |entry| entry.user.id == user_id }

  # One person's balance from one currency's expenses and payments, in the target.
  def net_minor(user_id, code)
    book = ledger[:books][code]
    book[:paid][user_id] - book[:share][user_id] + book[:out][user_id] - book[:in][user_id]
  end

  def paid_minor(user_id) = ledger[:books].values.sum { _1[:paid][user_id] }
  def share_minor(user_id) = ledger[:books].values.sum { _1[:share][user_id] }

  # Who owes whom from one currency's expenses and payments, in the target,
  # netted per pair: [[from_user_id, to_user_id, minor]].
  def pairwise(code)
    matrix = ledger[:books][code][:pairs]
    matrix.keys.map(&:sort).uniq.filter_map do |a, b|
      net = matrix[[ a, b ]] - matrix[[ b, a ]]
      next if net.zero?

      net.positive? ? [ a, b, net ] : [ b, a, -net ]
    end
  end

  # Fewest transfers that clear the group once everything is in one currency.
  def suggested_transfers
    creditors = entries.select(&:owed?).map { |e| [ e.user, e.net_minor ] }.sort_by { |(u, n)| [ -n, u.id ] }
    debtors = entries.select(&:owing?).map { |e| [ e.user, -e.net_minor ] }.sort_by { |(u, n)| [ -n, u.id ] }

    transfers = []
    ci = di = 0

    while ci < creditors.length && di < debtors.length
      creditor, credit = creditors[ci]
      debtor, debt = debtors[di]
      amount = [ credit, debt ].min

      if amount.positive?
        transfers << BalanceCalculator::Debt.new(
          from_user: debtor, to_user: creditor, currency: target_currency, amount_minor: amount
        )
      end

      creditors[ci] = [ creditor, credit - amount ]
      debtors[di] = [ debtor, debt - amount ]
      ci += 1 if creditors[ci][1].zero?
      di += 1 if debtors[di][1].zero?
    end

    transfers
  end

  def total_spend
    MoneyAmount.new(lines.sum { |line| line.converted_minor.to_i }, target_currency)
  end

  # A signed amount in one of the group's currencies, in the target currency.
  def convert(minor, currency)
    return minor if minor.zero? || currency.code == target_currency.code

    rate = rate_for(currency)
    return 0 if rate.nil?

    sign = minor.negative? ? -1 : 1
    sign * CurrencyConverter.call(
      amount_minor: minor.abs, from: currency, to: target_currency, rate:
    ).amount_minor
  end

  # Who owes whom for one expense, in the target: [{ [debtor, payer] => minor },
  # estimated?], or nil when there is no rate to convert it with.
  def expense_pairs(expense)
    figures = converted_figures(expense)
    figures && [ pairs_from(figures[0], figures[1]), figures[2] ]
  end


  private

  attr_reader :group, :calculator

  def ledger
    @ledger ||= begin
      books = Hash.new do |hash, code|
        hash[code] = { paid: Hash.new(0), share: Hash.new(0), out: Hash.new(0), in: Hash.new(0), pairs: Hash.new(0) }
      end
      totals = Hash.new(0)
      unconverted = Set.new
      estimated = false

      (@expenses || group.expenses.counted.includes(:currency, :expense_payers, :expense_splits)).each do |expense|
        figures = converted_figures(expense)
        if figures.nil?
          unconverted << expense.currency_code
          next
        end

        payers, splits, guessed = figures
        estimated ||= guessed
        book = books[expense.currency_code]
        totals[expense.currency_code] += payers.values.sum
        payers.each { |user_id, minor| book[:paid][user_id] += minor }
        splits.each { |user_id, minor| book[:share][user_id] += minor }
        pairs_from(payers, splits).each { |pair, minor| book[:pairs][pair] += minor }
      end

      (@settlements || group.settlements.active.includes(:currency)).each do |settlement|
        if settlement.currency_code != target_currency.code && rate_for(settlement.currency).nil?
          unconverted << settlement.currency_code
          next
        end

        estimated ||= settlement.currency_code != target_currency.code && !locked?(settlement.currency)
        minor = convert(settlement.amount_minor, settlement.currency)
        book = books[settlement.currency_code]
        book[:out][settlement.payer_id] += minor
        book[:in][settlement.recipient_id] += minor
        book[:pairs][[ settlement.payer_id, settlement.recipient_id ]] -= minor
      end

      { books:, totals:, unconverted:, estimated: }
    end
  end

  # Every participant owes each payer in proportion to what that payer put in.
  def pairs_from(payers, splits)
    splits.each_with_object(Hash.new(0)) do |(user_id, minor), pairs|
      next unless minor.positive?

      MinorUnitAllocator.allocate(total_minor: minor, weights: payers.to_a).each do |payer_id, amount|
        pairs[[ user_id, payer_id ]] += amount unless payer_id == user_id || amount.zero?
      end
    end
  end

  # [{ payer => minor }, { participant => minor }, estimated?] in the target,
  # or nil when there is no rate to convert it with.
  def converted_figures(expense)
    payers = expense.expense_payers.map { [ _1.user_id, _1.amount_minor ] }
    splits = expense.expense_splits.map { [ _1.user_id, _1.amount_minor ] }
    return [ payers.to_h, splits.to_h, false ] if expense.currency_code == target_currency.code

    if expense.base_currency_code == target_currency.code && (expense.rate_locked? || expense.custom_rate?)
      return [ expense.expense_payers.to_h { [ _1.user_id, _1.base_amount_minor ] },
               expense.expense_splits.to_h { [ _1.user_id, _1.base_amount_minor ] }, false ]
    end

    rate = rate_for(expense.currency)
    return nil if rate.nil?

    total = CurrencyConverter.call(amount_minor: expense.amount_minor, from: expense.currency,
                                   to: target_currency, rate:).amount_minor
    [ MinorUnitAllocator.allocate(total_minor: total, weights: payers),
      MinorUnitAllocator.allocate(total_minor: total, weights: splits), true ]
  end

  def provider_rate(currency)
    ExchangeRateProvider.new(from: currency, to: target_currency).rate
  rescue ArgumentError
    nil
  end

  def locked_rate_for(currency)
    group.expenses.active.unheld.rate_locked
         .where(currency_code: currency.code, base_currency_code: target_currency.code)
         .order(rate_locked_at: :desc)
         .pick(:exchange_rate)
  end

  # Net positions sum to zero in every source currency, so they must still sum
  # to zero after conversion. Rounding each one independently can leave a few
  # minor units of drift; it is absorbed by the largest position rather than
  # left to show up as a phantom debt.
  def balanced(raw)
    residual = raw.values.sum
    return raw if residual.zero? || raw.empty?

    anchor = raw.max_by { |_user, net| net.abs }.first
    raw.merge(anchor => raw[anchor] - residual)
  end
end
