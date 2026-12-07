# frozen_string_literal: true

# Pictures attached to a payment. Anyone who can see the payment can see and
# add them; only whoever added one can take it away again.
class PaymentProofsController < ApplicationController
  def show
    proof = PaymentProof.where(settlement: Settlement.visible_to(current_user)).find(params[:id])
    response.headers["Cache-Control"] = "private, max-age=86400"
    send_data proof.data, type: proof.content_type, filename: proof.filename,
                          disposition: params[:download] ? "attachment" : "inline"
  end

  def create
    settlement = Settlement.visible_to(current_user).find(params[:settlement_id])
    file = params.require(:file)
    proof = settlement.payment_proofs.new(
      uploaded_by: current_user, filename: file.original_filename.to_s.first(200),
      content_type: file.content_type, byte_size: file.size
    )
    proof.data = file.read if proof.valid?

    saved = proof.errors.none? && proof.save
    respond_to do |format|
      format.json do
        next render(json: { url: helpers.payment_path(settlement) }) if saved

        render json: { error: proof.errors.full_messages.to_sentence }, status: :unprocessable_entity
      end
      format.html do
        flash = saved ? { notice: "Picture added." } : { alert: proof.errors.full_messages.to_sentence }
        redirect_to helpers.payment_path(settlement), **flash
      end
    end
  end

  def destroy
    proof = PaymentProof.where(uploaded_by: current_user).find(params[:id])
    proof.destroy!
    redirect_to helpers.payment_path(proof.settlement), notice: "Picture removed."
  end
end
