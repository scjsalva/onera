# frozen_string_literal: true

# What a filtered expense list adds up to, worked out the way the chart that
# linked to it was: the expenses' converted figures, or - when the list is a
# budget's - the shares that budget counts. Only counted expenses are added;
# held and upcoming ones are listed but owe nothing yet.
class FilteredTotal
  def initialize(expenses, currency:, budget: nil)
    @expenses = Expense.counted.where(id: expenses.select(:id)).includes(:currency, :base_currency)
    @currency = budget ? budget.currency : currency
    @budget = budget
    @listed_ids = expenses.pluck(:id)
  end

  attr_reader :budget, :currency

  def total = MoneyAmount.new(minor, currency)
  def estimated? = counted.any? { _1.indicative_rate? || _1.base_currency_code != currency.code }
  def some_not_counted? = counted.size < @listed_ids.size
  def unconvertible = @unconvertible ||= Set.new

  private

  def counted = @counted ||= @expenses.to_a

  def minor
    @minor ||= if budget
      BudgetSpend.new(budget).counted_minor(counted.map(&:id))
    else
      counted.group_by(&:base_currency).sum do |base, rows|
        sum = rows.sum(&:base_amount_minor)
        next sum if base.code == currency.code

        CurrencyConverter.call(amount_minor: sum, from: base, to: currency).amount_minor
      rescue ArgumentError
        unconvertible << base.code
        0
      end
    end
  end
end
