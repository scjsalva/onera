# frozen_string_literal: true

# A receipt of what one person owes you - in one group, or across everything.
class ReceiptsController < ApplicationController
  def show
    @group = current_user.groups.find(params[:group_id]) if params[:group_id]
    @other = receipt_people(@group).find(params[:id])
    @receipt = Receipt.new(viewer: current_user, other: @other, group: @group)

    respond_to do |format|
      format.html
      format.json { render json: helpers.receipt_breakdown_json(@receipt, @group) }
      format.pdf do
        pdf = ReceiptPdf.new(@receipt, viewer: current_user, group: @group)
        send_data pdf.render, filename: pdf.filename, type: "application/pdf", disposition: "inline"
      end
    end
  end
end
