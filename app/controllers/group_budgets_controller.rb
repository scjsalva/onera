# frozen_string_literal: true

# A group's budget. Anyone in the group sets it up or changes it, and each
# person sets their own amount in it.
class GroupBudgetsController < ApplicationController
  before_action :load_group
  before_action :load_budget, except: %i[new create]
  before_action :refuse_archived, except: :show

  def show
    @spend = BudgetSpend.new(@budget)
  end

  def new
    return redirect_to(group_budget_path(@group)) if @group.budget

    @budget = @group.build_budget(name: "Budget", currency_code: @group.base_currency_code, starts_on: Date.current)
  end

  def create
    return redirect_to(group_budget_path(@group)) if @group.budget

    @budget = @group.build_budget
    save_and_redirect("The budget is set up. Everyone can set their own amount now.")
  end

  def edit; end

  def update = save_and_redirect("Budget updated.")

  def destroy
    @budget.destroy!
    redirect_to group_path(@group), notice: "The budget is deleted. The expenses stay as they are."
  end

  # Someone's own amount. Blank takes them out of the budget.
  def amount
    minor = MoneyAmount.from_major(params[:limit], @budget.currency).minor
    member = @budget.member_for(current_user)
    if minor.zero?
      member&.destroy!
    else
      (member || @budget.budget_members.build(user: current_user)).update!(limit_minor: minor)
    end
    redirect_to group_budget_path(@group), notice: minor.zero? ? "You're out of the budget." : "Your amount is set."
  end

  private

  def load_group
    @group = current_user.groups.find(params[:group_id])
  end

  def load_budget
    @budget = @group.budget or redirect_to(new_group_budget_path(@group))
  end

  def refuse_archived
    return unless @group.archived?

    redirect_to group_path(@group), alert: "#{@group.name} is archived. Reopen it from its settings first."
  end

  def save_and_redirect(notice)
    @budget.assign_attributes(params.expect(budget: %i[name currency_code starts_on ends_on repeat_unit repeat_every]))
    if @budget.save
      redirect_to group_budget_path(@group), notice:
    else
      flash.now[:alert] = @budget.errors.full_messages.to_sentence
      render(@budget.persisted? ? :edit : :new, status: :unprocessable_content)
    end
  end
end
