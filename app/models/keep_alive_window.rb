# frozen_string_literal: true

# Days when keep-awake turns itself on, and the hours it is on each of those
# days (Manila time, closing time not included). GitHub wakes the app between
# 6:30 and 8:00 every morning, so a window can't open before 7:00.
class KeepAliveWindow < ApplicationRecord
  EARLIEST = "07:00"
  CLOCK = /\A([01]\d|2[0-3]):[0-5]\d\z/

  normalizes :opens_at, :closes_at, with: ->(time) { time.strip.first(5) }

  validates :starts_on, :ends_on, presence: true
  validates :opens_at, :closes_at, format: { with: CLOCK, message: "must be a time" }
  validate :sensible_days_and_hours

  scope :upcoming, ->(on = Date.current) { where(ends_on: on..).order(:starts_on, :opens_at) }

  def self.covering?(at) = where(starts_on: ..at.to_date, ends_on: at.to_date..).any? { it.current?(at) }

  def current?(at = Time.current) = (starts_on..ends_on).cover?(at.to_date) && (opens_at...closes_at).cover?(clock(at))

  # When it next switches on, or nil once its last day is over.
  def next_opening(at = Time.current)
    day = [ starts_on, at.to_date ].max
    day += 1 if day == at.to_date && clock(at) >= opens_at
    Time.zone.parse("#{day} #{opens_at}") if day <= ends_on
  end

  def closing_today(at = Time.current) = Time.zone.parse("#{at.to_date} #{closes_at}")

  private

  def clock(at) = at.strftime("%H:%M")

  def sensible_days_and_hours
    errors.add(:ends_on, "can't be before the first day") if starts_on && ends_on && ends_on < starts_on
    return unless opens_at.to_s.match?(CLOCK) && closes_at.to_s.match?(CLOCK)

    errors.add(:opens_at, "can't be before 7:00 AM, when GitHub wakes the app") if opens_at < EARLIEST
    errors.add(:closes_at, "must be after the opening time") if closes_at <= opens_at
  end
end
