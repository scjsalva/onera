# frozen_string_literal: true

# Reminds someone what they owe you: a reminder for the screen they see on
# opening the app, and a notification in the bell.
class ReminderSender
  Result = Struct.new(:reminder, :error, keyword_init: true) do
    def success? = error.nil?
  end

  def self.call(...) = new(...).call

  def initialize(sender:, recipient:, group: nil)
    @sender = sender
    @recipient = recipient
    @group = group
  end

  def call
    first = recipient.name.split.first
    receipt = Receipt.new(viewer: sender, other: recipient, group:)
    return Result.new(error: "#{first} doesn't owe you anything#{" in #{group.name}" if group}.") unless receipt.total_minor.positive?
    return Result.new(error: "You've already reminded #{first} today.") if Reminder.recent?(sender:, recipient:, group:)

    amount = MoneyAmount.new(receipt.total_minor, receipt.currency)
    reminder = Reminder.create!(sender:, recipient:, group:, amount_minor: amount.minor, currency_code: amount.currency.code)
    routes = Rails.application.routes.url_helpers
    Notifier.deliver(
      user: recipient, actor: sender, group:, subject: reminder,
      kind: "payment.reminded",
      title: "#{sender.name} is reminding you",
      body: "You owe #{amount.format}#{" in #{group.name}" if group}.",
      url: group ? routes.group_receipt_path(group, sender) : routes.receipt_path(sender)
    )
    Result.new(reminder:)
  end

  private

  attr_reader :sender, :recipient, :group
end
