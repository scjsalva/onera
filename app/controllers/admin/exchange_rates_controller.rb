# frozen_string_literal: true

module Admin
  class ExchangeRatesController < ApplicationController
    include AdminOnly

    def refresh
      date = LiveRates.refresh!
      if date
        redirect_to admin_root_path, notice: "Latest rates are from #{date.strftime('%-d %b %Y')}."
      else
        redirect_to admin_root_path, alert: "Couldn't reach the rates feed. Try again in a bit."
      end
    end
  end
end
