# frozen_string_literal: true

class FundFeesController < ApplicationController
  before_action :load_fund

  def new
    @fee = @fund.fund_fees.new(currency_code: @fund.group.base_currency_code, incurred_on: Date.current)
  end

  def create
    result = writer.record(**fee_params.to_h.symbolize_keys.slice(:label, :amount, :currency_code, :user_id, :incurred_on))
    if result.success?
      redirect_to group_path(@group), notice: "Fee added to #{@fund.name}."
    else
      redirect_to new_group_fund_fee_path(@group), alert: result.errors.to_sentence
    end
  end

  def destroy
    @fund.fund_fees.pending.find(params[:id]).destroy!
    redirect_to group_path(@group), notice: "Fee removed."
  end

  def share_out
    result = writer.share_out
    redirect_to group_path(@group), **(result.success? ? { notice: "Fees shared out by what each person spent." }
                                                        : { alert: result.errors.to_sentence })
  end

  private

  def writer = FundFeeWriter.new(fund: @fund, actor: current_user)

  def fee_params = params.expect(fund_fee: %i[label amount currency_code user_id incurred_on])

  def load_fund
    @group = current_user.groups.find(params[:group_id])
    return redirect_to(group_path(@group), alert: "#{@group.name} is archived. Reopen it from its settings first.") if @group.archived?

    @fund = @group.fund or redirect_to(new_group_fund_path(@group))
  end
end
