# frozen_string_literal: true

# Turns one expense into a plan of monthly installments, or edits a plan.
#
# Every installment is written now, as an ordinary expense dated the day it
# falls due, so nothing has to run on that day: balances simply stop leaving
# it out once the date arrives (Expense.counted). Editing regenerates the
# schedule from the new inputs - installments are updated in place, ones past
# a shortened plan are voided, and ones brought back by a longer plan are
# restored - so the history of each row is kept.
#
# The whole expense is validated and split once, then spread across the
# months so that neither any month nor anybody's share of the plan drifts by a
# rounding cent.
class InstallmentPlanWriter < ExpenseWriter
  def self.call(...) = new(...).call

  # expense: an existing expense to edit. If it is not yet in a plan it
  # becomes the first installment of a new one.
  def initialize(actor:, params:, group: nil, owner: nil, expense: nil)
    params = params.to_h.deep_symbolize_keys
    super(group: expense ? expense.group : group, owner: expense ? expense.owner : owner,
          actor:, params: params.except(:installments))
    @schedule_params = params[:installments] || {}
    @expense = expense
    @plan = expense&.installment_plan
  end

  def call
    return Result.new(expense: @expense, errors: [ "A voided expense can't be edited" ]) if @expense&.voided?

    validate_inputs!
    validate_schedule!
    return failure(@expense || Expense.new) if errors.any?

    first = nil
    ActiveRecord::Base.transaction do
      plan = @plan || InstallmentPlan.new
      plan.update!(terms:, start_on: schedule_start, inputs: params.merge(fees: fees.map { _1.except(:amount_minor) }))

      slices.each_with_index do |slice, index|
        installment = write(plan, index + 1, slice)
        first ||= installment
      end
      void_beyond(plan)
      announce(first)
    rescue ActiveRecord::RecordInvalid => e
      errors.concat(e.record.errors.full_messages)
      raise ActiveRecord::Rollback
    end

    errors.any? ? failure(@expense || Expense.new) : success(first)
  end

  private

  def terms = @schedule_params[:terms].to_i

  # A plan's charges go on a month, not the whole plan.
  def fee_rows = []

  def schedule_start
    @schedule_start ||= begin
      value = @schedule_params[:start_on].presence
      value.is_a?(Date) ? value : (Date.parse(value.to_s) rescue spent_on)
    end
  end

  def validate_schedule!
    errors << "Choose between 2 and 120 installments" unless InstallmentPlan::TERMS.cover?(terms)
    if errors.empty? && amount_minor < terms
      errors << "That amount is too small to split into #{terms} installments"
    end
    errors << "Give each fee an amount above zero" if fees.any? { !_1[:amount_minor].positive? }
    errors << "Put each fee on an installment from 1 to #{terms}" if fees.any? { !(1..terms).cover?(_1[:number]) }
  end

  # Charges on top of a particular month - a processing fee, late interest.
  # Each is shared and paid in the same proportions as the plan itself.
  def fees
    @fees ||= rows(@schedule_params[:fees]).filter_map do |row|
      row = row.to_h.symbolize_keys
      next if row[:amount].blank?

      { number: row[:number].to_i, amount: row[:amount].to_s.strip, label: row[:label].to_s.strip.first(60).presence,
        amount_minor: currency ? MoneyAmount.from_major(row[:amount], currency).minor : 0 }
    end
  end

  # One slice per month: its amount, who paid it and who shares it.
  def slices
    months = MinorUnitAllocator.allocate(total_minor: amount_minor, weights: (1..terms).map { [ _1, 1 ] })
    splits = spread(months, split_result.allocations.to_h)
    payers = spread(months, payer_rows.to_h { |row| [ row[:user_id], row[:amount_minor] ] })

    (1..terms).map do |number|
      slice = { number:, amount_minor: months[number], splits: splits[number], payers: payers[number] }
      fees.select { _1[:number] == number }.reduce(slice) { |month, fee| add_fee(month, fee[:amount_minor]) }
    end
  end

  def add_fee(month, minor)
    share = MinorUnitAllocator.allocate(total_minor: minor, weights: split_result.allocations.to_a)
    paid = MinorUnitAllocator.allocate(total_minor: minor, weights: payer_rows.map { [ _1[:user_id], _1[:amount_minor] ] })
    month.merge(amount_minor: month[:amount_minor] + minor,
                splits: month[:splits].merge(share) { |_, a, b| a + b },
                payers: month[:payers].merge(paid) { |_, a, b| a + b })
  end

  # Each month is shared out in proportion to what each person still has left,
  # so every month adds up to its total and every person's months add up to
  # their whole share. The last month takes exactly what remains.
  def spread(months, totals)
    remaining = totals.dup
    months.transform_values do |month_minor|
      part = MinorUnitAllocator.allocate(total_minor: month_minor, weights: remaining.to_a)
      part.each { |key, minor| remaining[key] -= minor }
      part
    end
  end

  # Months added to a held plan are held with the rest of it.
  def hold_attributes = @expense&.held? ? { held_at: @expense.held_at, held_by: @expense.held_by } : super

  def write(plan, number, slice)
    installment = plan.expenses.find_by(installment_number: number) ||
                  (number == 1 && @expense && !@expense.installment? ? @expense : nil) ||
                  Expense.new(group:, owner: personal? ? owner : nil, created_by: actor, **hold_attributes)
    before = installment.persisted? ? RevisionRecorder.snapshot_for(installment) : nil
    restoring = installment.voided?

    Installment.new(group:, owner:, actor:, params:, plan:, slice:, due_on: plan.due_on(number),
                    expense: installment).apply
    installment.assign_attributes(voided_at: nil, voided_by: nil, void_reason: nil) if restoring
    installment.save!

    if before.nil?
      RevisionRecorder.record(installment, action: "created", actor:)
    else
      after = RevisionRecorder.snapshot_for(installment.reload)
      changed = after.each_with_object({}) { |(k, v), memo| memo[k] = { from: before[k], to: v } if before[k] != v }
      RevisionRecorder.record(installment, action: restoring ? "restored" : "edited", actor:, changed_fields: changed)
    end
    installment
  end

  def void_beyond(plan)
    plan.expenses.active.where("installment_number > ?", terms).find_each do |installment|
      installment.update!(voided_at: Time.current, voided_by: actor, void_reason: "Installment plan shortened")
      RevisionRecorder.record(installment, action: "voided", actor:,
                                           changed_fields: { void_reason: installment.void_reason })
    end
  end

  # One notification and one activity line for the plan, not one per month.
  def announce(first)
    total = MoneyAmount.new(amount_minor + fees.sum { _1[:amount_minor] }, currency)
    summary = "#{actor&.name || 'Someone'} #{@plan ? 'edited' : 'added'} #{params[:description].to_s.strip} " \
              "in #{terms} installments (#{total.format})"
    @plan ? Notifier.expense_updated(first, actor:) : Notifier.expense_created(first, actor:)
    ActivityRecorder.record(
      action: @plan ? "expense.edited" : (personal? ? "personal_expense.created" : "expense.created"),
      summary:, group:, actor:, subject: first,
      metadata: { amount_minor:, currency: currency.code, installments: terms }
    )
  end

  # The expense writer, narrowed to one month of the plan.
  class Installment < ExpenseWriter
    def initialize(plan:, slice:, due_on:, expense:, **)
      super(**)
      @plan = plan
      @slice = slice
      @due_on = due_on
      @expense = expense
    end

    def apply
      apply_attributes(@expense)
      @expense.assign_attributes(
        description: "#{params[:description].to_s.strip} (#{@slice[:number]}/#{@plan.terms})",
        installment_plan: @plan, installment_number: @slice[:number]
      )
      rebuild_children(@expense)
    end

    private

    def amount_minor = @slice[:amount_minor]
    def fee_rows = []
    def spent_on = @due_on
    def payer_rows = @slice[:payers].map { |user_id, minor| { user_id:, amount_minor: minor } }
    def split_result = SplitCalculator::Result.new(allocations: @slice[:splits], errors: [])
    def locked_rate = @expense.rate_locked? && !@expense.native_currency? ? @expense.exchange_rate : nil
  end
end
