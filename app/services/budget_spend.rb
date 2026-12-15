# frozen_string_literal: true

# What each person in a budget has spent in one of its periods, in the
# budget's currency. Spent follows the balances: voided expenses are out, and
# held ones and installments not yet due are "coming up" instead.
class BudgetSpend
  Standing = Struct.new(:member, :currency, :spent_minor, :coming_up_minor, keyword_init: true) do
    def user = member.user
    def limit = MoneyAmount.new(member.limit_minor, currency)
    def spent = MoneyAmount.new(spent_minor, currency)
    def coming_up = MoneyAmount.new(coming_up_minor, currency)
    def left = MoneyAmount.new(member.limit_minor - spent_minor, currency)
    def over? = spent_minor > member.limit_minor
    def used_ratio = spent_minor.fdiv(member.limit_minor)
  end

  attr_reader :budget, :period

  def initialize(budget, on: Date.current)
    @budget = budget
    @period = budget.period_for(on)
  end

  def standings
    @standings ||= budget.budget_members.includes(:user).map do |member|
      Standing.new(member:, currency: budget.currency,
                   spent_minor: spent_totals[member.user_id], coming_up_minor: coming_up_totals[member.user_id])
    end
  end

  def standing_for(user) = standings.find { it.member.user_id == user.id }

  # Everyone's shares that fall in the budget this period.
  def shares
    return ExpenseSplit.none if period.nil?

    splits = ExpenseSplit.joins(:expense).merge(Expense.active)
                         .where(user_id: budget.budget_members.select(:user_id), expenses: { spent_on: period })
    return splits.where(expenses: { group_id: budget.group_id, budget_excluded: false }) unless budget.personal?

    splits.where(BudgetTag.where(budget_id: budget.id)
                          .where("budget_tags.expense_id = expense_splits.expense_id AND budget_tags.user_id = expense_splits.user_id")
                          .arel.exists)
  end

  # A share in a budget's own currency, or nil when there is no rate to convert it.
  def in_budget_currency(split)
    expense = split.expense
    return split.base_amount_minor if expense.base_currency_code == budget.currency_code
    return split.amount_minor if expense.currency_code == budget.currency_code

    CurrencyConverter.call(amount_minor: split.amount_minor, from: expense.currency, to: budget.currency).amount_minor
  rescue ArgumentError
    unconvertible << expense.currency_code
    nil
  end

  # Currencies left out because nothing could convert them yet.
  def unconvertible = @unconvertible ||= Set.new

  private

  def spent_totals = @spent_totals ||= total(shares.merge(Expense.counted))

  def coming_up_totals = @coming_up_totals ||= total(shares.where.not(expense_id: Expense.counted.select(:id)))

  def total(splits)
    splits.includes(expense: %i[currency base_currency]).each_with_object(Hash.new(0)) do |split, sums|
      sums[split.user_id] += in_budget_currency(split).to_i
    end
  end
end
