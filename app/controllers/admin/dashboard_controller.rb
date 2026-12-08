# frozen_string_literal: true

module Admin
  # The one admin's view of the deployment: who is on it, whether it stayed
  # awake, and what it is running on. Read-only.
  class DashboardController < ApplicationController
    before_action :require_admin

    def show
      @counts = { "People" => User.where(fund_account: false).count, "Groups" => Group.count, "Expenses" => Expense.count,
                  "Installment plans" => InstallmentPlan.count, "Payments" => Settlement.count,
                  "Proof pictures" => PaymentProof.count }
      @database_bytes = sql_value("SELECT pg_database_size(current_database())")
      @proof_bytes = PaymentProof.sum(:byte_size)
      @latest_rates = ExchangeRate.group(:source).maximum(:rate_date)
      @commit = ENV["RENDER_GIT_COMMIT"].presence
    end

    def users
      @users = User.where(fund_account: false).order(:created_at)
      @group_counts = GroupMembership.group(:user_id).count
      @expense_counts = Expense.group(:created_by_id).count
    end

    def keep_alive
      @windows = KeepAlive.windows
      @events = KeepAliveEvent.recent_first.limit(300)
      @days = KeepAliveEvent.where(created_at: 14.days.ago..)
                            .group("date(created_at AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Manila')", :kind, :ok).count
    end

    private

    def require_admin
      raise ActionController::RoutingError, "Not Found" unless current_user.admin?
    end

    def sql_value(query) = ActiveRecord::Base.connection.select_value(query).to_i
  end
end
