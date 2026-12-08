# frozen_string_literal: true

class Withdrawal < ApplicationRecord
  belongs_to :group
  belongs_to :fund, optional: true
  belongs_to :withdrawn_by, class_name: "User", inverse_of: :withdrawals
  belongs_to :created_by, class_name: "User", optional: true, inverse_of: :created_withdrawals
  belongs_to :from_currency, class_name: "Currency", foreign_key: :from_currency_code, primary_key: :code, inverse_of: false
  belongs_to :to_currency, class_name: "Currency", foreign_key: :to_currency_code, primary_key: :code, inverse_of: false

  validates :from_amount_minor, :to_amount_minor, numericality: { greater_than: 0, only_integer: true }
  validates :withdrawn_on, presence: true
  validate :currencies_differ
  validate :belongs_together

  scope :recent_first, -> { order(withdrawn_on: :desc, id: :desc) }

  def from_amount = MoneyAmount.new(from_amount_minor, from_currency)
  def to_amount = MoneyAmount.new(to_amount_minor, to_currency)

  # One unit of what came out, in what was taken from the account.
  def rate = Withdrawal.rate(from_amount_minor, from_currency, to_amount_minor, to_currency)

  def self.rate(from_minor, from_currency, to_minor, to_currency)
    (BigDecimal(from_minor) / (10**from_currency.exponent)) / (BigDecimal(to_minor) / (10**to_currency.exponent))
  end

  # The rate a group's withdrawals actually got for a currency, paid for in
  # another: everything taken out over everything received, so a bigger
  # withdrawal counts for more. Nil when there were none.
  def self.rate_for(group, currency, paid_in)
    rows = group.withdrawals.where(to_currency_code: currency.code, from_currency_code: paid_in.code)
    return nil unless rows.exists?

    rate(rows.sum(:from_amount_minor), paid_in, rows.sum(:to_amount_minor), currency).round(6)
  end

  private

  def currencies_differ
    errors.add(:base, "Choose two different currencies") if from_currency_code == to_currency_code
  end

  def belongs_together
    errors.add(:withdrawn_by, "must be someone in the group") if withdrawn_by && group && !group.users.include?(withdrawn_by)
    errors.add(:fund, "must be this group's fund") if fund && fund.group_id != group_id
  end
end
