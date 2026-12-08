# frozen_string_literal: true

# Records a fee on a shared fund, and shares out the ones waiting to be.
#
# Either way a fee ends up as an ordinary expense the fund paid, so balances
# need nothing new. Shared fees go in proportion to each person's share of
# what the fund has paid for, measured in the group's currency so spending in
# pesos and in baht counts alike.
class FundFeeWriter
  Result = Struct.new(:errors, keyword_init: true) do
    def success? = errors.empty?
  end

  class Refused < StandardError; end

  def initialize(fund:, actor:)
    @fund = fund
    @actor = actor
  end

  def record(label:, amount:, currency_code:, user_id:, incurred_on:)
    currency = Currency.active.find_by(code: currency_code)
    return Result.new(errors: [ "Choose a currency" ]) unless currency

    fee = fund.fund_fees.new(
      label: label.to_s.strip.first(60).presence, currency:, created_by: actor,
      amount_minor: MoneyAmount.from_major(amount.presence || 0, currency).minor,
      user: user_id.present? ? fund.group.users.find_by(id: user_id) : nil,
      incurred_on: incurred_on.presence || Date.current
    )
    return Result.new(errors: fee.errors.full_messages) unless fee.valid?

    FundFee.transaction do
      fee.save!
      charge([ fee ], { fee.user_id => 1 }) if fee.user
    end
    Result.new(errors: [])
  rescue Refused => e
    Result.new(errors: [ e.message ])
  end

  def share_out
    weights = spending_weights
    return Result.new(errors: [ "Nobody has spent from #{fund.name} yet, so there is nothing to share the fees by" ]) if weights.empty?

    FundFee.transaction do
      fund.fund_fees.pending.where(user_id: nil).includes(:currency).group_by(&:currency).each_value do |fees|
        charge(fees, weights)
      end
    end
    Result.new(errors: [])
  rescue Refused => e
    Result.new(errors: [ e.message ])
  end

  # Each person's share of everything the fund has paid for, other than its
  # fees, in the group's currency.
  def spending_weights
    fee_expense_ids = fund.fund_fees.where.not(expense_id: nil).select(:expense_id)
    expenses = Expense.counted.where(group: fund.group).where.not(id: fee_expense_ids)
                      .where(id: ExpensePayer.where(user_id: fund.account_id).select(:expense_id))
                      .includes(:expense_payers, :expense_splits)

    expenses.each_with_object(Hash.new(0)) do |expense, weights|
      paid = expense.expense_payers.find { _1.user_id == fund.account_id }.base_amount_minor
      portion = BigDecimal(paid) / expense.base_amount_minor
      expense.expense_splits.each { weights[_1.user_id] += _1.base_amount_minor * portion }
    end.select { |_, weight| weight.positive? }
  end

  private

  attr_reader :fund, :actor

  def charge(fees, weights)
    currency = fees.first.currency
    total = fees.sum(&:amount_minor)
    shares = MinorUnitAllocator.allocate(total_minor: total, weights: weights.to_a).select { |_, minor| minor.positive? }
    major = ->(minor) { MoneyAmount.new(minor, currency).to_input }

    result = ExpenseCreator.call(group: fund.group, actor:, params: {
      description: "#{fund.name}: #{fees.map(&:description).uniq.to_sentence}".first(200),
      currency_code: currency.code, amount: major.(total), split_method: "fixed",
      spent_on: fees.map(&:incurred_on).max.to_s,
      payers: [ { user_id: fund.account_id, amount: major.(total) } ],
      participants: shares.map { |user_id, minor| { user_id:, split_value: major.(minor) } }
    })
    raise Refused, result.errors.to_sentence unless result.success?

    fees.each { _1.update!(expense: result.expense) }
  end
end
