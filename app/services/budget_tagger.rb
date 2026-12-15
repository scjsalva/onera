# frozen_string_literal: true

# Sets which of someone's personal budgets their share of an expense is in.
# An installment plan is tagged as a whole, like it is held or voided.
class BudgetTagger
  def self.call(...) = new(...).call

  def initialize(expense:, user:, budget_ids:)
    @expense = expense
    @user = user
    @budget_ids = user.budgets.where(id: Array(budget_ids)).ids
  end

  def call
    BudgetTag.transaction do
      expenses.each do |record|
        tags = BudgetTag.where(expense: record, user:)
        tags.where.not(budget_id: budget_ids).destroy_all
        (budget_ids - tags.pluck(:budget_id)).each { BudgetTag.create!(budget_id: it, expense: record, user:) }
      end
    end
  end

  private

  attr_reader :expense, :user, :budget_ids

  def expenses
    records = expense.installment_plan ? expense.installment_plan.expenses.active : [ expense ]
    records.select { it.expense_splits.any? { |split| split.user_id == user.id } }
  end
end
