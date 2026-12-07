# frozen_string_literal: true

# Payments, inside a group (nested under it) or directly between two friends
# (top level, no group). Direct ones always involve the person recording them.
class SettlementsController < ApplicationController
  before_action :load_group
  before_action :refuse_when_archived, only: %i[new create edit update void]
  before_action :load_settlement, only: %i[show edit update void]

  def index
    @settlements = scope.recent_first.includes(:payer, :recipient, :currency, :created_by)
    return @calculator = BalanceCalculator.new(@group) if @group

    @debts = outstanding_debts
    render :direct_index
  end

  def show
    @proofs = @settlement.payment_proofs.without_data.order(:created_at).includes(:uploaded_by)
    @revisions = @settlement.revisions.recent_first.includes(:actor)
  end

  def new
    @debts = outstanding_debts
    @settlement = Settlement.new(
      group: @group,
      payer_id: params[:payer_id].presence || current_user.id,
      recipient_id: params[:recipient_id].presence,
      currency_code: params[:currency_code].presence || default_currency_code,
      settled_on: Date.current
    )
    @prefill_amount = params[:amount].presence
  end

  def create
    return redirect_to(settlements_path, alert: "A payment between friends has to involve you.") unless involves_me?

    result = SettlementCreator.call(group: @group, actor: current_user, params: settlement_params)

    if result.success?
      redirect_to helpers.payment_path(result.settlement), notice: "Payment recorded. Its receipt is ready to download."
    else
      redirect_back fallback_location: payments_home, alert: result.errors.to_sentence
    end
  end

  def edit; end

  def update
    return redirect_to(settlements_path, alert: "A payment between friends has to involve you.") unless involves_me?

    result = SettlementUpdater.call(settlement: @settlement, actor: current_user, params: settlement_params)

    if result.success?
      redirect_to payments_home, notice: "Payment updated."
    else
      redirect_to helpers.edit_payment_path(@settlement), alert: result.errors.to_sentence
    end
  end

  def void
    result = SettlementVoider.call(settlement: @settlement, actor: current_user)
    redirect_to payments_home,
                notice: result.success? ? "Payment voided. It stays in the history." : nil,
                alert: result.errors.first
  end

  private

  def load_group
    @group = current_user.groups.find(params[:group_id]) if params[:group_id]
  end

  # An archived group is a record of what happened, not somewhere to keep
  # recording.
  def refuse_when_archived
    return unless @group&.archived?

    redirect_to group_path(@group),
                alert: "#{@group.name} is archived. Reopen it from its settings to record payments."
  end

  def scope = @group ? @group.settlements : Settlement.direct.involving(current_user.id)

  def load_settlement
    @settlement = scope.find(params[:id])
  end

  def default_currency_code = @group ? @group.base_currency_code : current_user.preferred_currency_code

  def outstanding_debts
    return DirectLedger.new(current_user).debts_for_me unless @group

    calculator = BalanceCalculator.new(@group)
    calculator.currencies.select { |c| calculator.active_in?(c.code) }.flat_map { |c| calculator.pairwise_debts(c) }
  end

  def payments_home = @group ? group_settlements_path(@group) : settlements_path

  def involves_me?
    @group || [ settlement_params[:payer_id], settlement_params[:recipient_id] ].map(&:to_s).include?(current_user.id.to_s)
  end

  def settlement_params
    params.require(:settlement).permit(:payer_id, :recipient_id, :currency_code, :amount,
                                       :settled_on, :payment_method, :note, :exchange_rate,
                                       :settles_currency_code, :covers_from, :covers_to)
  end
end
