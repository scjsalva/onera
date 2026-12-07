# frozen_string_literal: true

class KeepAliveEvent < ApplicationRecord
  KINDS = %w[boot self_ping external].freeze
  KEEP_FOR = 60.days

  validates :kind, inclusion: { in: KINDS }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def self.record(kind, ok: true, **attrs)
    create!(kind:, ok:, **attrs)
  rescue StandardError => e
    Rails.logger.warn("[KeepAlive] could not record #{kind}: #{e.message}")
  end

  def self.prune! = where(created_at: ...KEEP_FOR.ago).delete_all
end
