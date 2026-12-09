# frozen_string_literal: true

# What one person owes another for the expenses dated within a range, both
# ends inclusive, net of payments already made for dates in that range.
#
# Only a suggestion for the payment form: balances never look at it, and the
# amount stays editable. Installments are included by their date whether or
# not it has arrived, so paying for the coming months ahead is possible.
# Debts are apportioned exactly as BalanceCalculator and DirectLedger do it.
class RangeDue
  def self.call(...) = new(...).call

  # group: nil for what two friends owe each other outside any group.
  # except: a payment being edited, which must not count against itself.
  def initialize(debtor:, creditor:, currency:, dates:, group: nil, except: nil)
    @debtor = debtor
    @creditor = creditor
    @currency = currency
    @dates = dates
    @group = group
    @except = except
  end

  def call
    owed = expenses.sum { |expense| owed_on(expense, @debtor.id, @creditor.id) - owed_on(expense, @creditor.id, @debtor.id) }
    paid = settlements.sum { |settlement| settlement.payer_id == @debtor.id ? settlement.amount_minor : -settlement.amount_minor }

    MoneyAmount.new([ owed - paid, 0 ].max, @currency)
  end

  private

  def expenses
    scope = @group ? @group.expenses : Expense.personal.involving(@debtor.id).where(id: Expense.involving(@creditor.id).select(:id))
    scope.active.unheld.where(currency_code: @currency.code, spent_on: @dates).includes(:expense_payers, :expense_splits)
  end

  def settlements
    scope = @group ? @group.settlements : Settlement.direct
    pair = [ @debtor.id, @creditor.id ]
    scope = scope.active.where(currency_code: @currency.code, payer_id: pair, recipient_id: pair)
                 .where(covers_from: ..@dates.end, covers_to: @dates.begin..)
    @except ? scope.where.not(id: @except.id) : scope
  end

  # What `from` owes `to` on this expense: from's share, apportioned across
  # the payers by what each put in.
  def owed_on(expense, from, to)
    split = expense.expense_splits.detect { |s| s.user_id == from }
    return 0 if split.nil? || !split.amount_minor.positive?

    weights = expense.expense_payers.map { |p| [ p.user_id, p.amount_minor ] }
    MinorUnitAllocator.allocate(total_minor: split.amount_minor, weights:).fetch(to, 0)
  end
end
