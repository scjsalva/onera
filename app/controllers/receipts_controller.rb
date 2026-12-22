# frozen_string_literal: true

# A receipt of what one person owes you - in one group, or across everything.
class ReceiptsController < ApplicationController
  def show
    @group = current_user.groups.find(params[:group_id]) if params[:group_id]
    @other = people(@group).find(params[:id])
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

  private

  # Only people you share something with: the group's members, or anyone
  # in a group with you or connected to you.
  def people(group)
    return User.where(id: group.group_memberships.select(:user_id)).where.not(id: current_user.id) if group

    ids = GroupMembership.where(group_id: current_user.groups.select(:id)).select(:user_id)
    User.where(id: ids).or(User.where(id: current_user.friends.select(:id))).where.not(id: current_user.id)
  end
end
