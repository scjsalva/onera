# frozen_string_literal: true

class InstallmentPlan < ApplicationRecord
  TERMS = (2..120)

  has_many :expenses, -> { order(:installment_number) }, dependent: :restrict_with_error, inverse_of: :installment_plan

  validates :terms, inclusion: { in: TERMS }
  validates :start_on, presence: true

  def due_on(number) = start_on >> (number - 1)

  def fees = Array(inputs["fees"]).map(&:symbolize_keys)
  def fees_on(number) = fees.select { _1[:number].to_i == number }

  # What the expense form needs to edit the plan: the whole expense as it was
  # typed in, not one month of it.
  def form_values
    values = inputs.symbolize_keys
    rows = ->(value) { (value.is_a?(Hash) ? value.values : Array(value)).map(&:symbolize_keys) }
    values.slice(:description, :amount, :currency_code, :notes, :split_method).merge(
      group_id: values[:group_id].presence&.to_i,
      category_id: values[:category_id].presence&.to_i,
      spent_on: start_on.to_s,
      payers: rows.(values[:payers]).map { |row| row.slice(:user_id, :amount).merge(user_id: row[:user_id].to_i) },
      participants: rows.(values[:participants]).map { |row| row.slice(:user_id, :split_value).merge(user_id: row[:user_id].to_i) },
      installments: { terms:, start_on: start_on.to_s, fees: fees.map { _1.slice(:number, :amount, :label) } }
    )
  end
end
