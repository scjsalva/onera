# frozen_string_literal: true

# Personal budgets: only their owner sees them.
class BudgetsController < ApplicationController
  before_action :load_budget, only: %i[show edit update destroy]

  def index
    @spends = current_user.budgets.includes(:currency).order(:name).map { BudgetSpend.new(it) }
  end

  def show
    @spend = BudgetSpend.new(@budget)
    @shares = @spend.shares.includes(expense: %i[group currency base_currency]).order("expenses.spent_on DESC, expenses.id DESC")
  end

  def new
    @budget = current_user.budgets.build(currency_code: current_user.preferred_currency_code, starts_on: Date.current)
  end

  def create
    @budget = current_user.budgets.build
    save_and_redirect("#{params.dig(:budget, :name)} is set up.")
  end

  def edit; end

  def update = save_and_redirect("Budget updated.")

  def destroy
    @budget.destroy!
    redirect_to budgets_path, notice: "#{@budget.name} deleted."
  end

  private

  def load_budget
    @budget = current_user.budgets.find(params[:id])
  end

  def save_and_redirect(notice)
    @budget.assign_attributes(params.expect(budget: %i[name currency_code starts_on ends_on repeat_unit repeat_every]))
    member = @budget.member_for(current_user) || @budget.budget_members.build(user: current_user)
    member.limit_minor = MoneyAmount.from_major(params.dig(:budget, :limit), @budget.currency || Currency.find("PHP")).minor

    Budget.transaction do
      @budget.save!
      member.save!
    end
    redirect_to budget_path(@budget), notice:
  rescue ActiveRecord::RecordInvalid => e
    flash.now[:alert] = e.record.errors.full_messages.to_sentence
    render(@budget.persisted? ? :edit : :new, status: :unprocessable_content)
  end
end
