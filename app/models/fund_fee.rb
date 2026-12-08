# frozen_string_literal: true

# No user means shared by how much each person spent from the fund.
class FundFee < ApplicationRecord
  belongs_to :fund
  belongs_to :user, optional: true
  belongs_to :expense, optional: true
  belongs_to :created_by, class_name: "User", optional: true, inverse_of: :created_fund_fees
  belongs_to :currency, foreign_key: :currency_code, primary_key: :code, inverse_of: false

  validates :amount_minor, numericality: { greater_than: 0, only_integer: true }
  validates :incurred_on, presence: true
  validate :user_is_in_the_group

  scope :pending, -> { where(expense_id: nil) }

  def amount = MoneyAmount.new(amount_minor, currency)
  def pending? = expense_id.nil?
  def description = label.presence || "Fund fee"

  private

  def user_is_in_the_group
    errors.add(:user, "must be someone in the group") if user && fund && !fund.group.users.include?(user)
  end
end
