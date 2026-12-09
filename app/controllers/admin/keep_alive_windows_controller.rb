# frozen_string_literal: true

module Admin
  # The keep-alive schedule, and the switch that stops it whatever the schedule says.
  class KeepAliveWindowsController < ApplicationController
    include AdminOnly

    def create
      window = KeepAliveWindow.new(params.expect(keep_alive_window: %i[starts_on ends_on opens_at closes_at]))
      if window.save
        redirect_to admin_keep_alive_path, notice: "Window added."
      else
        redirect_to admin_keep_alive_path, alert: window.errors.full_messages.to_sentence
      end
    end

    def destroy
      KeepAliveWindow.find(params[:id]).destroy!
      redirect_to admin_keep_alive_path, notice: "Window removed."
    end

    def switch
      KeepAliveEvent.record(KeepAlive.suspended? ? "resumed" : "suspended")
      redirect_to admin_keep_alive_path, notice: KeepAlive.suspended? ? "Keep-alive suspended." : "Keep-alive resumed."
    end
  end
end
