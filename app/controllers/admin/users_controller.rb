# frozen_string_literal: true

module Admin
  # One person, and the two ways to shut them out: revoking access, which can
  # be undone, and anonymizing, which can't.
  class UsersController < ApplicationController
    include AdminOnly

    before_action :set_user
    before_action :refuse_the_admin, only: %i[access anonymize]

    def show
      @group_count = @user.group_memberships.count
      @expense_count = Expense.where(created_by: @user).count
    end

    def access
      @user.update!(revoked_at: @user.revoked? ? nil : Time.current)
      redirect_to admin_user_path(@user),
                  notice: @user.revoked? ? "#{@user.name} can no longer sign in." : "#{@user.name} can sign in again."
    end

    def anonymize
      result = UserAnonymizer.call(user: @user, actor: current_user)
      if result.success?
        redirect_to admin_user_path(@user), notice: "Anonymized. They now show as #{@user.name}."
      else
        redirect_to admin_user_path(@user), alert: result.errors.to_sentence
      end
    end

    private

    def set_user = @user = User.where(fund_account: false).find(params[:id])

    def refuse_the_admin
      redirect_to admin_user_path(@user), alert: "That's your own account." if @user == current_user
    end
  end
end
