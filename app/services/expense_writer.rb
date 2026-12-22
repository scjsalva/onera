# frozen_string_literal: true

# Shared machinery for creating and updating an expense.
#
# The client may send a preview of the split, but nothing it sends is trusted:
# the amount, the exchange rate, the per-payer conversion and every share are
# recomputed here before anything is written.
class ExpenseWriter
  Result = Struct.new(:expense, :errors, keyword_init: true) do
    def success? = errors.empty?
  end

  def initialize(actor:, params:, group: nil, owner: nil)
    @group = group
    @owner = owner
    @actor = actor
    @params = params.to_h.deep_symbolize_keys
    @errors = []
  end

  private

  attr_reader :group, :owner, :actor, :params, :errors

  def personal? = group.nil?

  def currency
    @currency ||= Currency.active.find_by(code: params[:currency_code].presence || base_currency.code)
  end

  # A group's currency governs its expenses. Outside a group there is no group
  # currency, so the owner's own primary currency takes over.
  def base_currency
    @base_currency ||=
      if kept_lock? then locked_expense.base_currency
      elsif group then group.base_currency
      else owner.preferred_currency
      end
  end

  def amount_minor
    @amount_minor ||= MoneyAmount.from_major(params[:amount].presence || 0, currency).minor
  end

  # Charges on top of the amount, in the expense's currency. The amount typed
  # in, and what the payers put in, stay the bill before them.
  def fee_rows
    @fee_rows ||= rows(params[:fees]).filter_map do |row|
      next if row[:amount].blank?

      { label: row[:label].to_s.strip.first(60).presence, user_id: row[:user_id].presence&.to_i,
        amount_minor: currency ? MoneyAmount.from_major(row[:amount], currency).minor : 0 }
    end
  end

  def total_minor = amount_minor + fee_rows.sum { _1[:amount_minor] }

  # Whoever paid the bill paid its fees too, in the same proportions.
  def payer_fees
    @payer_fees ||= MinorUnitAllocator.allocate(total_minor: total_minor - amount_minor,
                                                weights: payer_rows.map { [ _1[:user_id], _1[:amount_minor] ] })
  end

  # The conversion done here is indicative: it exists so the form can show
  # roughly what a foreign expense costs in the group's currency, and it is
  # recalculated on every edit. The rate that the money actually follows is
  # stamped on later by RateLocker at settle-up. The one exception is an
  # expense whose rate is already locked - that rate is reused verbatim so an
  # edit can never quietly re-convert a settled figure.
  def conversion
    @conversion ||= CurrencyConverter.call(
      amount_minor: total_minor,
      from: currency,
      to: base_currency,
      rate: locked_rate || custom_rate,
      on: spent_on
    )
  rescue ArgumentError
    # No rate on file for this pair. The expense is still perfectly valid in
    # its own currency, so it is stored unconverted and shows up at settle-up
    # as a currency that needs a rate before it can be consolidated.
    CurrencyConverter::Result.new(amount_minor: total_minor, rate: BigDecimal(1))
  end

  # The expense being rewritten, whose locked rate may carry over. Nil for a new one.
  def locked_expense = nil

  # A lock survives an edit only while the expense stays in the currency it was
  # locked for; it then keeps both the rate and the currency it was locked into.
  def kept_lock?
    previous = locked_expense
    return false unless previous&.rate_locked? && !previous.native_currency?

    (params[:currency_code].presence || previous.currency_code) == previous.currency_code
  end

  def locked_rate = kept_lock? ? (custom_rate || locked_expense.exchange_rate) : nil

  # The rate the person typed in, or worked out from the amount their bank
  # actually charged, if they gave either.
  def custom_rate
    return @custom_rate if defined?(@custom_rate)

    value = if params[:converted_amount].present?
      CurrencyConverter.rate_between(amount_minor: total_minor, from: currency,
                                     converted_minor: MoneyAmount.from_major(params[:converted_amount], base_currency).minor,
                                     to: base_currency)
    elsif params[:exchange_rate].present?
      BigDecimal(params[:exchange_rate].to_s) rescue nil
    end
    @custom_rate = value&.positive? ? value : nil
  end

  def rate_source
    return "native" if currency.code == base_currency.code

    return "locked" if locked_rate

    custom_rate ? "custom" : "indicative"
  end

  def spent_on
    @spent_on ||= begin
      value = params[:spent_on].presence
      value.is_a?(Date) ? value : (Date.parse(value.to_s) rescue Date.current)
    end
  end

  # Nested form fields arrive as an index-keyed hash ({"0" => {...}}) rather
  # than an array, so both shapes are flattened to a plain list of rows.
  def rows(value)
    case value
    when nil then []
    when Array then value
    else value.respond_to?(:values) ? value.values : Array(value)
    end
  end

  def payer_rows
    # No payers sent for a groupless expense means the owner paid for it
    # themselves - the common case, and the one the simple form posts.
    if personal? && rows(params[:payers]).empty?
      return @payer_rows ||= [ { user_id: owner.id, amount_minor: } ]
    end

    @payer_rows ||= rows(params[:payers]).filter_map do |row|
      user_id = row[:user_id].presence&.to_i
      next if user_id.nil?

      minor = MoneyAmount.from_major(row[:amount].presence || 0, currency).minor
      next if minor.zero?

      { user_id:, amount_minor: minor }
    end
  end

  def participant_rows
    if personal? && rows(params[:participants]).empty?
      return @participant_rows ||= [ { user_id: owner.id, split_value: nil } ]
    end

    @participant_rows ||= rows(params[:participants]).filter_map do |row|
      user_id = row[:user_id].presence&.to_i
      next if user_id.nil?

      { user_id:, split_value: row[:split_value].presence }
    end
  end

  def split_method
    params[:split_method].presence || "equal"
  end

  def split_result
    @split_result ||= SplitCalculator.new(
      total_minor: amount_minor,
      split_method:,
      participants: participant_rows.map { |row| { user_id: row[:user_id], value: row[:split_value] } },
      currency:
    ).call
  end

  # The base-currency total is converted once and then apportioned, so the
  # converted parts always add back up to the converted whole.
  def base_allocation(weights)
    MinorUnitAllocator.allocate(total_minor: conversion.amount_minor, weights:)
  end

  def validate_inputs!
    errors << "Choose a currency" if currency.nil?
    errors << "Enter an amount greater than zero" if currency && !amount_minor.positive?
    errors << "Choose who paid" if payer_rows.empty?
    errors << "Choose who is sharing this expense" if participant_rows.empty?

    return if errors.any?

    payer_total = payer_rows.sum { |row| row[:amount_minor] }
    if payer_total != amount_minor
      errors << "Payer amounts must add up to #{MoneyAmount.new(amount_minor, currency).format} " \
                "(they currently add up to #{MoneyAmount.new(payer_total, currency).format})"
    end

    errors.concat(split_result.errors) unless split_result.valid?
    validate_fees!
  end

  def validate_fees!
    errors << "Give each fee an amount above zero" if fee_rows.any? { !_1[:amount_minor].positive? }
    involved = (payer_rows + participant_rows).map { _1[:user_id] } - [ group&.fund&.account_id ]
    errors << "A fee can only go on someone on the expense" if fee_rows.any? { _1[:user_id] && involved.exclude?(_1[:user_id]) }
  end

  # Created on hold: listed for everyone, counted by nobody until released.
  def hold_attributes = params[:hold] == "1" ? { held_at: Time.current, held_by: actor } : {}

  def apply_attributes(expense)
    expense.assign_attributes(
      description: params[:description],
      notes: params[:notes].presence,
      category_id: params[:category_id].presence,
      currency_code: currency.code,
      amount_minor: total_minor,
      base_currency_code: base_currency.code,
      exchange_rate: conversion.rate,
      base_amount_minor: conversion.amount_minor,
      spent_on: spent_on,
      spent_time: params[:spent_time].presence,
      split_method: split_method,
      rate_source: rate_source,
      rate_locked_at: case rate_source
                      when "native" then expense.rate_locked_at || Time.current
                      when "locked" then expense.rate_locked_at
                      end
    )
  end

  def rebuild_children(expense)
    paid = payer_rows.map { |row| [ row[:user_id], row[:amount_minor] + payer_fees.fetch(row[:user_id], 0) ] }
    payer_base = base_allocation(paid)
    expense.expense_payers.destroy_all if expense.persisted?
    paid.each do |user_id, minor|
      expense.expense_payers.build(
        user_id:, amount_minor: minor, fee_minor: payer_fees.fetch(user_id, 0),
        base_amount_minor: payer_base.fetch(user_id, 0)
      )
    end

    expense.expense_fees.destroy_all if expense.persisted?
    fee_rows.each_with_index do |fee, position|
      expense.expense_fees.build(fee.slice(:label, :user_id, :amount_minor).merge(position:))
    end

    expense.expense_participants.destroy_all if expense.persisted?
    participant_rows.each do |row|
      expense.expense_participants.build(user_id: row[:user_id], split_value: row[:split_value])
    end

    allocations = FeeSpreader.call(split_result.allocations, fee_rows)
    split_base = base_allocation(allocations.to_a)
    expense.expense_splits.destroy_all if expense.persisted?
    allocations.each do |user_id, minor|
      expense.expense_splits.build(
        user_id: user_id,
        amount_minor: minor,
        base_amount_minor: split_base.fetch(user_id, 0)
      )
    end
  end

  def failure(expense) = Result.new(expense:, errors: errors.uniq)
  def success(expense) = Result.new(expense:, errors: [])
end
