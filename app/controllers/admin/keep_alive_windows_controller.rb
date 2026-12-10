# frozen_string_literal: true

module Admin
  # The keep-awake switch, and the schedule that turns it on by itself.
  class KeepAliveWindowsController < ApplicationController
    include AdminOnly

    def create
      window = KeepAliveWindow.new(params.expect(keep_alive_window: %i[starts_on ends_on opens_at closes_at]))
      if window.save
        redirect_to admin_keep_alive_path, notice: "Added to the schedule."
      else
        redirect_to admin_keep_alive_path, alert: window.errors.full_messages.to_sentence
      end
    end

    def destroy
      KeepAliveWindow.find(params[:id]).destroy!
      redirect_to admin_keep_alive_path, notice: "Removed from the schedule."
    end

    def switch
      KeepAliveEvent.record(KeepAlive.on? ? "switched_off" : "switched_on")
      redirect_to admin_keep_alive_path, notice: KeepAlive.on? ? "Keep awake is on." : "Keep awake is off."
    end
  end
end
