# frozen_string_literal: true

# Paths for a payment whether it belongs to a group or is between two friends.
module PaymentsHelper
  def new_payment_path(group, **params)
    group ? new_group_settlement_path(group, **params) : new_settlement_path(**params)
  end

  def payment_path(settlement)
    settlement.group ? group_settlement_path(settlement.group, settlement) : settlement_path(settlement)
  end

  def edit_payment_path(settlement)
    settlement.group ? edit_group_settlement_path(settlement.group, settlement) : edit_settlement_path(settlement)
  end

  def void_payment_path(settlement)
    settlement.group ? void_group_settlement_path(settlement.group, settlement) : void_settlement_path(settlement)
  end

  def payments_path_for(group) = group ? group_settlements_path(group) : settlements_path

  def covered_dates_label(settlement)
    return unless settlement.covers_dates?

    from, to = settlement.covers_from, settlement.covers_to
    return "for #{to.strftime('%-d %b %Y')}" if from == to

    start = from.year == to.year ? from.strftime(from.month == to.month ? "%-d" : "%-d %b") : from.strftime("%-d %b %Y")
    "for #{start}–#{to.strftime('%-d %b %Y')}"
  end
end
