# frozen_string_literal: true

class RemindersController < ApplicationController
  # The screen someone sees on opening the app when they've been reminded.
  # Each reminder shows once; anything since paid is skipped.
  def index
    unseen = current_user.reminders_received.unseen.includes(:sender, :group).order(created_at: :desc)
    @reminders = unseen.select(&:outstanding?).uniq { [ it.sender_id, it.group_id ] }
    unseen.update_all(seen_at: Time.current)
    @continue = safe_return_path(params[:return_to])
    redirect_to @continue if @reminders.empty?
  end

  def create
    group = current_user.groups.find(params[:group_id]) if params[:group_id].present?
    recipient = receipt_people(group).find(params[:user_id])
    result = ReminderSender.call(sender: current_user, recipient:, group:)
    message = result.success? ? "Reminder sent to #{recipient.name.split.first}." : result.error

    respond_to do |format|
      format.json { render json: { message: }, status: result.success? ? :ok : :unprocessable_content }
      format.html { redirect_back_or_to root_path, (result.success? ? :notice : :alert) => message }
    end
  end

  private

  def safe_return_path(path)
    path.is_a?(String) && path.start_with?("/") && !path.start_with?("//") ? path : root_path
  end
end
