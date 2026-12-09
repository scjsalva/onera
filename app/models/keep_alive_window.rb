# frozen_string_literal: true

# A stretch of time when keep-awake turns itself on, from one moment to
# another. The end is not included.
class KeepAliveWindow < ApplicationRecord
  validates :starts_at, :ends_at, presence: true
  validate :ends_after_it_starts

  scope :upcoming, ->(at = Time.current) { where("ends_at > ?", at).order(:starts_at) }

  def self.covering?(at) = where(starts_at: ..at).where("ends_at > ?", at).exists?

  def current?(at = Time.current) = starts_at <= at && ends_at > at

  private

  def ends_after_it_starts
    errors.add(:ends_at, "must be after the start") if starts_at && ends_at && ends_at <= starts_at
  end
end
