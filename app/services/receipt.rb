# frozen_string_literal: true

# What one person owes another, laid out like a receipt: what they owe for,
# what comes off, and the total. Every line is in one currency - the group's,
# or the viewer's for everything at once - and an expense not yet converted
# is shown at today's rate and marked as an estimate.
#
# Group lines come from the same per-expense conversion as the balances, so
# the total is exactly what the balances say.
class Receipt
  Line = Struct.new(:date, :description, :place, :minor, :estimated, :expense, keyword_init: true) do
    def estimated? = estimated
  end

  attr_reader :viewer, :other, :currency, :missing

  # group: one group, or nil for every group the two share plus what is
  # between just the two of them.
  def initialize(viewer:, other:, group: nil)
    @viewer = viewer
    @other = other
    @group = group
    @currency = group ? group.base_currency : viewer.preferred_currency
    @missing = Set.new
  end

  def group_scoped? = @group.present?

  # Positive lines: they owe you. Negative: you owe them, or already paid.
  def charges = lines.select { _1.minor.positive? }
  def deductions = lines.select { _1.minor.negative? }.map { |line| line.dup.tap { it.minor = -line.minor } }
  def total_minor = lines.sum(&:minor)
  def total = MoneyAmount.new(total_minor, currency)
  def estimated? = lines.any?(&:estimated?)
  def empty? = lines.empty?

  def lines
    @lines ||= (groups.flat_map { group_lines(_1) } + (group_scoped? ? [] : direct_lines))
               .reject { _1.minor.zero? }.sort_by { [ _1.date, _1.description ] }
  end

  private

  attr_reader :group

  def groups
    return [ group ] if group

    viewer.groups.active.where(id: other.groups.select(:id)).includes(:base_currency).ordered.to_a
  end

  def group_lines(group)
    consolidation = BalanceCalculator.new(group).consolidated(currency)
    ids = [ viewer.id, other.id ]

    expenses = group.expenses.counted.involving(viewer.id).involving(other.id)
                    .includes(:currency, :expense_payers, :expense_splits).order(:spent_on, :id)
    rows = expenses.filter_map do |expense|
      pairs, estimated = consolidation.expense_pairs(expense)
      if pairs.nil?
        missing << expense.currency_code
        next
      end

      Line.new(date: expense.spent_on, description: expense.description, place: group.name, expense:,
               minor: pairs[[ other.id, viewer.id ]] - pairs[[ viewer.id, other.id ]], estimated:)
    end

    rows + group.settlements.active.where(payer_id: ids, recipient_id: ids).includes(:currency).filter_map do |settlement|
      if consolidation.rate_for(settlement.currency).nil?
        missing << settlement.currency_code
        next
      end

      minor = consolidation.convert(settlement.amount_minor, settlement.currency)
      payment_line(settlement, settlement.payer_id == other.id ? -minor : minor, group.name,
                   settlement.currency_code != currency.code && !consolidation.locked?(settlement.currency))
    end
  end

  # Between just the two of them each debt stays in its own currency, so here
  # it is only ever shown converted at today's rate.
  def direct_lines
    ledger = DirectLedger.new(viewer)
    rows = ledger.expenses.select { |e| (e.expense_splits.map(&:user_id) + e.expense_payers.map(&:user_id)).include?(other.id) }
                 .filter_map do |expense|
      payers = expense.expense_payers.map { [ _1.user_id, _1.amount_minor ] }
      owed = ->(debtor, payer) {
        split = expense.expense_splits.detect { _1.user_id == debtor }&.amount_minor.to_i
        split.positive? ? MinorUnitAllocator.allocate(total_minor: split, weights: payers).fetch(payer, 0) : 0
      }
      minor = convert(owed.(other.id, viewer.id) - owed.(viewer.id, other.id), expense.currency)
      next if minor.nil?

      Line.new(date: expense.spent_on, description: expense.description, place: nil, expense:, minor:,
               estimated: expense.currency_code != currency.code)
    end

    rows += ledger.settlements.select { [ _1.payer_id, _1.recipient_id ].sort == [ viewer.id, other.id ].sort }.filter_map do |settlement|
      minor = convert(settlement.amount_minor, settlement.currency)
      next if minor.nil?

      payment_line(settlement, settlement.payer_id == other.id ? -minor : minor, nil, settlement.currency_code != currency.code)
    end

    rows + rounding(ledger, rows)
  end

  # Converting each line rounds each one; converting what's owed in each
  # currency - as the balances do - rounds once. The difference is shown.
  def rounding(ledger, rows)
    owed = ledger.debts_for_me.select { [ _1.from_user.id, _1.to_user.id ].include?(other.id) }.sum do |debt|
      minor = convert(debt.amount_minor, debt.currency).to_i
      debt.from_user.id == other.id ? minor : -minor
    end
    difference = owed - rows.sum(&:minor)
    return [] if difference.zero?

    [ Line.new(date: Date.current, description: "Rounding", place: nil, minor: difference, estimated: true) ]
  end

  def payment_line(settlement, minor, place, estimated)
    description = settlement.payer_id == other.id ? "#{other.name.split.first} paid you" : "You paid #{other.name.split.first}"
    Line.new(date: settlement.settled_on, description:, place:, minor:, estimated:)
  end

  def convert(minor, from)
    return minor if from.code == currency.code

    CurrencyConverter.call(amount_minor: minor.abs, from:, to: currency).amount_minor * (minor.negative? ? -1 : 1)
  rescue ArgumentError
    missing << from.code
    nil
  end
end
