# frozen_string_literal: true

# A group's shared fund. Its name, and its place in every expense, payment and
# balance, belong to its account - a user row that is a member of the group
# but never a person. The holder is the member keeping the cash.
class Fund < ApplicationRecord
  belongs_to :group
  belongs_to :account, class_name: "User", inverse_of: :fund
  belongs_to :holder, class_name: "User", inverse_of: :held_funds
  has_many :withdrawals, dependent: :nullify
  has_many :fund_fees, dependent: :destroy

  validate :holder_is_in_the_group

  delegate :name, to: :account

  # What is left in the fund, per currency, for the currencies that have any.
  # The ledger knows what went in and came out in each currency; a withdrawal
  # then turns some of one currency into another, and a fee not yet shared out
  # has already left.
  def cash_left(calculator = BalanceCalculator.new(group))
    left = Hash.new(0)
    calculator.standing_for(account_id)&.positions&.each { left[_1.currency] -= _1.net_minor }
    withdrawals.includes(:from_currency, :to_currency).each do |withdrawal|
      left[withdrawal.from_currency] -= withdrawal.from_amount_minor
      left[withdrawal.to_currency] += withdrawal.to_amount_minor
    end
    fund_fees.pending.includes(:currency).each { left[_1.currency] -= _1.amount_minor }
    left.reject { |_, minor| minor.zero? }.map { |currency, minor| MoneyAmount.new(minor, currency) }
  end

  private

  def holder_is_in_the_group
    return if holder.nil? || group.nil?
    return if !holder.fund_account? && holder.member_of?(group)

    errors.add(:holder, "must be someone in the group")
  end
end
