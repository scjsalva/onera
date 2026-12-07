# frozen_string_literal: true

# No user means it is shared the same way as the expense.
class ExpenseFee < ApplicationRecord
  belongs_to :expense
  belongs_to :user, optional: true

  validates :amount_minor, numericality: { greater_than: 0, only_integer: true }

  delegate :currency, to: :expense

  def amount = MoneyAmount.new(amount_minor, currency)
end
