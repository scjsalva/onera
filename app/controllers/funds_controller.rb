# frozen_string_literal: true

# Setting up a group's shared fund and changing its name or who holds it.
class FundsController < ApplicationController
  before_action :load_group

  def new
    return redirect_to(edit_group_fund_path(@group)) if @group.fund

    @fund = Fund.new(group: @group, holder: current_user)
  end

  def create
    return redirect_to(group_path(@group)) if @group.fund

    @fund = Fund.new(group: @group, holder: @group.users.find_by(id: params.dig(:fund, :holder_id)))
    name = params.dig(:fund, :name).to_s.strip.presence || "Shared fund"

    ActiveRecord::Base.transaction do
      @fund.account = User.create!(name:, username: "fund-#{SecureRandom.hex(6)}", fund_account: true,
                                   avatar_style: "shapes", preferred_currency_code: @group.base_currency_code)
      GroupMembership.create!(group: @group, user: @fund.account)
      @fund.save!
      ActivityRecorder.record(action: "fund.created", summary: "#{current_user.name} set up #{name}",
                              group: @group, actor: current_user, subject: @fund)
    end
    redirect_to group_path(@group), notice: "#{name} is set up. Everyone can pay into it now."
  rescue ActiveRecord::RecordInvalid => e
    redirect_to new_group_fund_path(@group), alert: e.record.errors.full_messages.to_sentence
  end

  def edit
    @fund = @group.fund or redirect_to(new_group_fund_path(@group))
  end

  def update
    @fund = @group.fund
    name = params.dig(:fund, :name).to_s.strip.presence || @fund.name
    holder = @group.users.find_by(id: params.dig(:fund, :holder_id)) || @fund.holder

    Fund.transaction do
      @fund.account.update!(name:)
      @fund.update!(holder:)
    end
    redirect_to group_path(@group), notice: "#{name} updated."
  rescue ActiveRecord::RecordInvalid => e
    redirect_to edit_group_fund_path(@group), alert: e.record.errors.full_messages.to_sentence
  end

  private

  def load_group
    @group = current_user.groups.find(params[:group_id])
    return unless @group.archived?

    redirect_to group_path(@group), alert: "#{@group.name} is archived. Reopen it from its settings first."
  end
end
