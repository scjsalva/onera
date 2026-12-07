# frozen_string_literal: true

# A real-world payment between two people. Settlements move balances but never
# touch the expenses that created them.
class Settlement < ApplicationRecord
  # Null for a payment between two friends outside any group.
  belongs_to :group, optional: true
  belongs_to :payer, class_name: "User", inverse_of: :settlements_made
  belongs_to :recipient, class_name: "User", inverse_of: :settlements_received
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :voided_by, class_name: "User", optional: true
  belongs_to :currency, foreign_key: :currency_code, primary_key: :code, inverse_of: :settlements
  belongs_to :base_currency, class_name: "Currency", foreign_key: :base_currency_code,
                             primary_key: :code, inverse_of: false

  # Set when a settlement clears a consolidated, rate-locked balance rather
  # than a balance held natively in one currency.
  belongs_to :settles_currency, class_name: "Currency", foreign_key: :settles_currency_code,
                                primary_key: :code, optional: true, inverse_of: false

  has_many :revisions, as: :revisable, dependent: :destroy
  has_many :payment_proofs, dependent: :destroy

  validates :amount_minor, numericality: { greater_than: 0, only_integer: true }
  validates :base_amount_minor, numericality: { greater_than: 0, only_integer: true }
  validates :exchange_rate, numericality: { greater_than: 0 }
  validates :settled_on, presence: true
  validates :note, length: { maximum: 500 }
  validates :payment_method, length: { maximum: 60 }
  validate :parties_are_distinct
  validate :parties_belong_to_group
  validate :covered_dates_are_a_range

  scope :active, -> { where(voided_at: nil) }
  scope :direct, -> { where(group_id: nil) }
  scope :recent_first, -> { order(settled_on: :desc, created_at: :desc, id: :desc) }
  scope :involving, ->(user_id) { where(payer_id: user_id).or(where(recipient_id: user_id)) }
  scope :in_period, ->(from, to) { where(settled_on: from..to) }
  # Every payment this person may look at: their groups', and their own
  # payments with friends.
  scope :visible_to, ->(user) { where(group_id: user.groups.select(:id)).or(direct.involving(user.id)) }

  def voided? = voided_at.present?

  def amount = MoneyAmount.new(amount_minor, currency)
  def base_amount = MoneyAmount.new(base_amount_minor, base_currency)
  def converted? = currency_code != base_currency_code

  def summary = "#{payer.name} paid #{recipient.name}"

  def covers_dates? = covers_from.present?
  def covered_dates = covers_dates? ? (covers_from..covers_to) : nil

  private

  def covered_dates_are_a_range
    return if covers_from.blank? && covers_to.blank?
    return errors.add(:base, "Give both ends of the dates this payment covers") if covers_from.blank? || covers_to.blank?

    errors.add(:base, "The dates this payment covers end before they start") if covers_to < covers_from
  end

  def parties_are_distinct
    return if payer_id.blank? || payer_id != recipient_id

    errors.add(:recipient_id, "must be someone other than the payer")
  end

  def parties_belong_to_group
    return parties_are_friends if group.blank?

    member_ids = group.group_memberships.pluck(:user_id).to_set
    return if [ payer_id, recipient_id ].compact.all? { |id| member_ids.include?(id) }

    errors.add(:base, "Both people must be members of the group")
  end

  # Outside a group the only thing connecting two people is that they added
  # each other, so that is what makes the payment allowed.
  def parties_are_friends
    return if payer.blank? || recipient.blank?
    return if payer.friends_with?(recipient)

    errors.add(:base, "You can only settle up with people you've added")
  end
end
