# frozen_string_literal: true

# Someone asking a person who owes them to pay up, in one group or across
# everything. Shown to the person once, on the next page they open.
class Reminder < ApplicationRecord
  # One a day per person and place, so it stays a nudge.
  GAP = 20.hours

  belongs_to :sender, class_name: "User"
  belongs_to :recipient, class_name: "User"
  belongs_to :group, optional: true

  scope :unseen, -> { where(seen_at: nil) }

  def amount = MoneyAmount.new(amount_minor, Currency.find(currency_code))

  # What the recipient still owes the sender there now, or nil once it's paid.
  def receipt
    @receipt ||= Receipt.new(viewer: recipient, other: sender, group:)
  end

  def outstanding? = receipt.total_minor.negative?

  # Where the recipient owes the sender, each paid separately: a payment in
  # one group, or outside groups, only clears what's owed there.
  #   [[group or nil, MoneyAmount], ...]
  def debts
    return [ [ group, MoneyAmount.new(-receipt.total_minor, receipt.currency) ] ] if group

    in_groups = recipient.groups.active.where(id: sender.groups.select(:id)).ordered.filter_map do |shared|
      owed = Receipt.new(viewer: recipient, other: sender, group: shared).total_minor
      [ shared, MoneyAmount.new(-owed, shared.base_currency) ] if owed.negative?
    end
    direct = DirectLedger.new(recipient).debts_for_me.select { it.from_user.id == recipient_id && it.to_user.id == sender_id }
    in_groups + direct.map { [ nil, it.amount ] }
  end

  def self.recent?(sender:, recipient:, group:)
    where(sender:, recipient:, group:).where(created_at: GAP.ago..).exists?
  end
end
