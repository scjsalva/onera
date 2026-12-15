# frozen_string_literal: true

# Puts someone's share of an expense into one of their personal budgets. It
# names the expense and the person rather than the share row, because shares
# are rebuilt every time an expense is edited.
class BudgetTag < ApplicationRecord
  belongs_to :budget
  belongs_to :expense, inverse_of: :budget_tags
  belongs_to :user, inverse_of: :budget_tags

  validates :expense_id, uniqueness: { scope: %i[budget_id user_id] }
  validate :own_share_in_own_budget

  private

  def own_share_in_own_budget
    return if budget.nil? || expense.nil?

    errors.add(:budget, "must be one of your own") unless budget.personal? && budget.owner_id == user_id
    errors.add(:expense, "has no share of yours") unless expense.expense_splits.exists?(user_id:)
  end
end
