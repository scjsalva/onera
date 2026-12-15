# frozen_string_literal: true

# An amount someone means to spend. A personal budget belongs to one person,
# who tags their share of any expense into it. A group's budget counts every
# expense in the group except those left out of it, and each member sets their
# own amount. Either can run once or start again every so many days, weeks,
# months or years from its first day; only someone's own share counts.
class Budget < ApplicationRecord
  REPEATS = %w[day week month year].freeze

  belongs_to :owner, class_name: "User", optional: true, inverse_of: :budgets
  belongs_to :group, optional: true, inverse_of: :budget
  belongs_to :currency, foreign_key: :currency_code, primary_key: :code, inverse_of: :budgets
  has_many :budget_members, dependent: :destroy
  has_many :budget_tags, dependent: :destroy

  validates :name, presence: true, length: { maximum: 60 }
  validates :starts_on, presence: true
  validates :repeat_unit, inclusion: { in: REPEATS }, allow_nil: true
  validates :repeat_every, numericality: { only_integer: true, in: 1..365 }
  validate :belongs_to_one_person_or_group
  validate :ends_after_it_starts

  normalizes :repeat_unit, with: ->(unit) { unit.presence }

  def personal? = group_id.nil?

  def repeats? = repeat_unit.present?

  # The run of days that holds the day, or nil before it starts or after it ends.
  def period_for(day = Date.current)
    return if day < starts_on || (ends_on && day > ends_on)
    return starts_on..ends_on unless repeats?

    count = estimated_periods_before(day)
    count -= 1 while period_start(count) > day
    count += 1 while period_start(count + 1) <= day
    period_start(count)..[ period_start(count + 1) - 1, ends_on ].compact.min
  end

  # Today, or the budget's first or last day when today is outside it, so a
  # finished budget still shows how it ended.
  def nearest_day(today = Date.current) = [ [ today, starts_on ].max, ends_on ].compact.min

  def member_for(user) = budget_members.find_by(user:)

  private

  def period_start(count) = starts_on.advance("#{repeat_unit}s": count * repeat_every)

  def estimated_periods_before(day)
    months = ((day.year * 12) + day.month) - ((starts_on.year * 12) + starts_on.month)
    span =
      case repeat_unit
      when "day" then (day - starts_on).to_i
      when "week" then (day - starts_on).to_i / 7
      when "month" then months
      else months / 12
      end
    span / repeat_every
  end

  def belongs_to_one_person_or_group
    errors.add(:base, "A budget belongs to a person or to a group") if owner_id.present? == group_id.present?
  end

  def ends_after_it_starts
    errors.add(:ends_on, "can't be before the first day") if starts_on && ends_on && ends_on < starts_on
  end
end
