# frozen_string_literal: true

module Api
  # Powers the live preview in the expense form.
  #
  # The preview is computed by the same SplitCalculator that persists the real
  # figures, so what the form shows is what will be saved - but it is still
  # only a preview. Submitting recalculates everything from scratch and the
  # client's numbers are discarded.
  class SplitPreviewsController < BaseController
    def create
      group = current_user.groups.find_by(id: preview_params[:group_id])
      currency = Currency.active.find_by(code: preview_params[:currency_code]) || current_user.preferred_currency
      target = group ? group.base_currency : current_user.preferred_currency

      total = MoneyAmount.from_major(preview_params[:amount].presence || 0, currency)
      result = SplitCalculator.new(
        total_minor: total.minor,
        split_method: preview_params[:split_method].presence || "equal",
        participants: participants,
        currency:
      ).call

      splits = FeeSpreader.call(result.allocations, fees(currency))
      render json: {
        valid: result.valid? && payer_error.nil?,
        errors: (result.errors + [ payer_error ]).compact,
        total: money_json(total),
        splits: splits.map { |user_id, minor| { user_id:, **money_json(MoneyAmount.new(minor, currency)) } },
        conversion: conversion_json(MoneyAmount.new(total.minor + fees(currency).sum { it[:amount_minor] }, currency), currency, target),
        budgets: budget_previews(own_share(group, total, splits, currency), currency)
      }
    end

    private

    def preview_params
      params.permit(:group_id, :amount, :currency_code, :exchange_rate, :converted_amount, :split_method, :spent_on, :terms, :budgets,
                    participants: %i[user_id split_value], payers: %i[user_id amount], fees: %i[user_id amount])
    end

    def spent_on = (Date.parse(preview_params[:spent_on].to_s) rescue Date.current)

    def fees(currency)
      rows(preview_params[:fees]).filter_map do |row|
        minor = MoneyAmount.from_major(row[:amount].presence || 0, currency).minor
        { user_id: row[:user_id].presence&.to_i, amount_minor: minor } if minor.positive?
      end
    end

    def rows(value)
      case value
      when nil then []
      when Array then value
      else value.respond_to?(:values) ? value.values : Array(value)
      end
    end

    def participants
      rows(preview_params[:participants]).filter_map do |row|
        next if row[:user_id].blank?

        { user_id: row[:user_id].to_i, value: row[:split_value] }
      end
    end

    def payer_error
      currency = Currency.active.find_by(code: preview_params[:currency_code]) || current_user.preferred_currency
      paid_rows = rows(preview_params[:payers]).filter_map do |row|
        next if row[:user_id].blank?

        MoneyAmount.from_major(row[:amount].presence || 0, currency).minor
      end
      return nil if paid_rows.empty?

      total = MoneyAmount.from_major(preview_params[:amount].presence || 0, currency)
      paid = paid_rows.sum
      return nil if paid == total.minor

      "Payers add up to #{MoneyAmount.new(paid, currency).format} of #{total.format}"
    end

    # What the person adding it will have spent of it: everything when it is
    # only theirs, and one month's worth of an installment plan.
    def own_share(group, total, splits, currency)
      mine = if group.nil? && rows(preview_params[:participants]).empty?
        total.minor + fees(currency).sum { it[:amount_minor] }
      else
        splits.to_h[current_user.id].to_i
      end
      terms = preview_params[:terms].to_i
      terms > 1 ? mine / terms : mine
    end

    # The person's budgets running on the expense's date, with what is left
    # in each before and after their share.
    def budget_previews(share_minor, currency)
      return [] if preview_params[:budgets].blank?

      on = spent_on
      group_budget = current_user.groups.find_by(id: preview_params[:group_id])&.budget
      [ group_budget, *current_user.budgets.includes(:currency).order(:name) ].compact.filter_map do |budget|
        standing = BudgetSpend.new(budget, on:).standing_for(current_user)
        next if standing.nil? || budget.period_for(on).nil?

        share = CurrencyConverter.call(amount_minor: share_minor, from: currency, to: budget.currency).amount_minor
        after = standing.left.minor - share
        { id: budget.id, name: budget.name, group: !budget.personal?, left: money_json(standing.left),
          after: money_json(MoneyAmount.new(after, budget.currency)), over: after.negative? }
      rescue ArgumentError
        { id: budget.id, name: budget.name, group: !budget.personal?, left: money_json(standing.left), after: nil, over: false }
      end
    end

    # The guide figure shown under the amount. Explicitly an estimate: the rate
    # that the money follows is chosen later, at settle-up.
    def conversion_json(total, currency, target)
      return { applicable: false } if currency.code == target.code || total.minor.zero?

      custom = if preview_params[:converted_amount].present?
        CurrencyConverter.rate_between(amount_minor: total.minor, from: currency,
                                       converted_minor: MoneyAmount.from_major(preview_params[:converted_amount], target).minor, to: target)
      elsif preview_params[:exchange_rate].present?
        BigDecimal(preview_params[:exchange_rate].to_s) rescue nil
      end
      custom = nil unless custom&.positive?
      converted = CurrencyConverter.call(amount_minor: total.minor, from: currency, to: target, rate: custom, on: spent_on)
      latest = ExchangeRateProvider.new(from: currency, to: target).rate
      {
        applicable: true,
        estimated: custom.nil?,
        latest_rate: latest&.round(6)&.to_s("F"),
        rate: converted.rate.round(6).to_s("F"),
        target: CurrencyPresenter.new(target).as_json,
        amount: money_json(MoneyAmount.new(converted.amount_minor, target)),
        amount_input: MoneyAmount.new(converted.amount_minor, target).to_input
      }
    rescue ArgumentError
      { applicable: true, estimated: true, unavailable: true, target: CurrencyPresenter.new(target).as_json }
    end
  end
end
