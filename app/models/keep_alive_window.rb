# frozen_string_literal: true

# A stretch of days, and the hours in each (Manila time), when the app keeps
# itself awake. Both dates are included; the closing time is not.
class KeepAliveWindow < ApplicationRecord
  CLOCK = /\A([01]\d|2[0-3]):[0-5]\d\z/

  validates :starts_on, :ends_on, presence: true
  validates :opens_at, :closes_at, format: { with: CLOCK, message: "must be a time like 07:00" }
  validate :ends_after_it_starts

  scope :ordered, -> { order(:starts_on, :opens_at) }

  def self.covering?(local)
    clock = local.strftime("%H:%M")
    where(starts_on: ..local.to_date, ends_on: local.to_date..)
      .where("opens_at <= :clock AND closes_at > :clock", clock:).exists?
  end

  private

  def ends_after_it_starts
    errors.add(:ends_on, "can't be before the start") if starts_on && ends_on && ends_on < starts_on
    errors.add(:closes_at, "must be after the opening time") if opens_at.to_s >= closes_at.to_s
  end
end
