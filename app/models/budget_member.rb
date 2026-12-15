# frozen_string_literal: true

# Someone's own amount in a budget.
class BudgetMember < ApplicationRecord
  belongs_to :budget
  belongs_to :user, inverse_of: :budget_members

  validates :limit_minor, numericality: { only_integer: true, greater_than: 0 }
  validates :user_id, uniqueness: { scope: :budget_id }
  validate :belongs_to_the_budget

  private

  def belongs_to_the_budget
    return if budget.nil? || user.nil?
    return if budget.personal? ? user_id == budget.owner_id : user.member_of?(budget.group)

    errors.add(:user, "can't have an amount in this budget")
  end
end
