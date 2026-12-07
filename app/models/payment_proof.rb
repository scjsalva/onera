# frozen_string_literal: true

class PaymentProof < ApplicationRecord
  CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  MAX_BYTES = 1.megabyte
  PER_PAYMENT = 5

  belongs_to :settlement
  belongs_to :uploaded_by, class_name: "User", optional: true

  validates :filename, presence: true, length: { maximum: 200 }
  validates :content_type, inclusion: { in: CONTENT_TYPES, message: "must be a JPEG, PNG or WebP picture" }
  validates :byte_size, numericality: { greater_than: 0, less_than_or_equal_to: MAX_BYTES,
                                        message: "must be under 1 MB" }
  validate :room_on_the_payment, on: :create

  # Listing proofs must not drag every picture out of the database with it.
  scope :without_data, -> { select(column_names - [ "data" ]) }

  private

  def room_on_the_payment
    return if settlement.nil? || settlement.payment_proofs.count < PER_PAYMENT

    errors.add(:base, "A payment can hold #{PER_PAYMENT} pictures")
  end
end
