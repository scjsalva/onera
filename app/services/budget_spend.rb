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

  def initialize(budget, on: budget.nearest_day)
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

  # What everyone's counted shares come to by category, largest first.
  def by_category
    counted.each_with_object(Hash.new(0)) { |(split, minor), sums| sums[split.expense.category&.name || "Uncategorised"] += minor }
           .sort_by { -it.last }
  end

  # What everyone's counted shares come to on each day of the period so far.
  def by_day
    sums = counted.each_with_object(Hash.new(0)) { |(split, minor), memo| memo[split.expense.spent_on] += minor }
    return [] if sums.empty?

    (period.begin..[ period.end, Date.current ].compact.min).map { [ it, sums[it] ] }
  end

  # How far through the period today is, or nil when it has no end.
  def elapsed_ratio(today = Date.current)
    return if period.nil? || period.end.nil?

    ((today - period.begin).to_i + 1).clamp(0, period.count).fdiv(period.count)
  end

  # What the counted shares of just these expenses come to.
  def counted_minor(expense_ids)
    ids = expense_ids.to_set
    counted.sum { |split, minor| ids.include?(split.expense_id) ? minor : 0 }
  end

  # One person's counted shares, each in the budget's currency.
  def counted_for(user) = counted.select { |split, _| split.user_id == user.id }

  # Currencies left out because nothing could convert them yet.
  def unconvertible = @unconvertible ||= Set.new

  private

  def counted
    @counted ||= shares.merge(Expense.counted).includes(expense: %i[currency base_currency category])
                       .map { [ it, in_budget_currency(it).to_i ] }
  end

  def spent_totals
    @spent_totals ||= counted.each_with_object(Hash.new(0)) { |(split, minor), sums| sums[split.user_id] += minor }
  end

  def coming_up_totals = @coming_up_totals ||= total(shares.where.not(expense_id: Expense.counted.select(:id)))

  def total(splits)
    splits.includes(expense: %i[currency base_currency]).each_with_object(Hash.new(0)) do |split, sums|
      sums[split.user_id] += in_budget_currency(split).to_i
    end
  end
end
