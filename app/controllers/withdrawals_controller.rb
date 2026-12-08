# frozen_string_literal: true

class WithdrawalsController < ApplicationController
  before_action :load_group

  def new
    fund = @group.fund
    @withdrawal = @group.withdrawals.new(
      fund:, withdrawn_by: fund&.holder || current_user, from_currency_code: @group.base_currency_code,
      to_currency_code: Currency.active.ordered.where.not(code: @group.base_currency_code).pick(:code),
      withdrawn_on: Date.current
    )
  end

  def create
    from = Currency.active.find_by(code: withdrawal_params[:from_currency_code])
    to = Currency.active.find_by(code: withdrawal_params[:to_currency_code])
    withdrawal = @group.withdrawals.new(
      from_currency: from, to_currency: to, created_by: current_user,
      withdrawn_by: @group.users.find_by(id: withdrawal_params[:withdrawn_by_id]),
      fund: withdrawal_params[:from_fund] == "1" ? @group.fund : nil,
      from_amount_minor: from && MoneyAmount.from_major(withdrawal_params[:from_amount].presence || 0, from).minor,
      to_amount_minor: to && MoneyAmount.from_major(withdrawal_params[:to_amount].presence || 0, to).minor,
      withdrawn_on: withdrawal_params[:withdrawn_on].presence || Date.current
    )

    if withdrawal.save
      ActivityRecorder.record(
        action: "withdrawal.created", group: @group, actor: current_user, subject: withdrawal,
        summary: "#{current_user.name} recorded a withdrawal: #{withdrawal.from_amount.format} → #{withdrawal.to_amount.format}"
      )
      redirect_to group_path(@group), notice: "Withdrawal recorded. #{rate_line(withdrawal)}."
    else
      redirect_to new_group_withdrawal_path(@group), alert: withdrawal.errors.full_messages.to_sentence
    end
  end

  def destroy
    withdrawal = @group.withdrawals.find(params[:id])
    withdrawal.destroy!
    ActivityRecorder.record(action: "withdrawal.deleted", group: @group, actor: current_user,
                            summary: "#{current_user.name} removed a withdrawal: #{withdrawal.from_amount.format} → #{withdrawal.to_amount.format}")
    redirect_to group_path(@group), notice: "Withdrawal removed."
  end

  private

  def rate_line(withdrawal) = helpers.withdrawal_rate(withdrawal)

  def withdrawal_params
    params.expect(withdrawal: %i[from_amount from_currency_code to_amount to_currency_code withdrawn_by_id
                                 withdrawn_on from_fund])
  end

  def load_group
    @group = current_user.groups.find(params[:group_id])
    return unless @group.archived?

    redirect_to group_path(@group), alert: "#{@group.name} is archived. Reopen it from its settings first."
  end
end
