# frozen_string_literal: true

# A held expense is a draft everyone can see: listed with the rest, but left
# out of every balance and total until it is released. Release treats it as
# newly added, so a foreign-currency one waits for its rate to be locked again
# like any other new expense.
class ExpenseHolder
  Result = Struct.new(:expense, :errors, keyword_init: true) do
    def success? = errors.empty?
  end

  def initialize(expense:, actor:)
    @expense = expense
    @actor = actor
  end

  def hold
    return failure("A voided expense can't be held") if expense.voided?
    return failure("This expense is already on hold") if expense.held?

    ActiveRecord::Base.transaction do
      siblings.each do |record|
        record.update!(held_at: Time.current, held_by: actor)
        RevisionRecorder.record(record, action: "held", actor:)
      end
      expense.reload
      Notifier.expense_held(expense, actor:)
      record_activity("held")
    end

    Result.new(expense:, errors: [])
  end

  def release
    return failure("This expense is not on hold") unless expense.held?

    ActiveRecord::Base.transaction do
      siblings.each do |record|
        unlock = !record.native_currency? && record.rate_locked?
        record.update!(held_at: nil, held_by: nil, **(unlock ? { rate_locked_at: nil, rate_locked_by: nil } : {}))
        RevisionRecorder.record(record, action: "released", actor:)
      end
      expense.reload
      Notifier.expense_released(expense, actor:)
      record_activity("released")
    end

    Result.new(expense:, errors: [])
  end

  private

  attr_reader :expense, :actor

  def failure(message) = Result.new(expense:, errors: [ message ])

  # Held and released with the rest of its plan, the same as voiding.
  def siblings
    scope = expense.installment? ? expense.installment_plan.expenses : Expense.where(id: expense.id)
    scope.active
  end

  def record_activity(verb)
    ActivityRecorder.record(
      action: "expense.#{verb}",
      summary: "#{actor&.name || 'Someone'} #{verb == 'held' ? 'put' : 'released'} #{expense.description}#{' on hold' if verb == 'held'}",
      group: expense.group, actor:, subject: expense
    )
  end
end
