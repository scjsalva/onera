# frozen_string_literal: true

# Puts fees on top of everyone's shares. A fee on one person is theirs alone;
# a shared one goes in proportion to what each person already owes, so on an
# itemised bill whoever ate more pays more of the service charge.
module FeeSpreader
  module_function

  # shares: { user_id => minor }. fees: [{ user_id:, amount_minor: }].
  def call(shares, fees)
    fees.reduce(shares.to_h) do |total, fee|
      part =
        if fee[:user_id]
          { fee[:user_id] => fee[:amount_minor] }
        else
          MinorUnitAllocator.allocate(total_minor: fee[:amount_minor], weights: shares.to_a)
        end
      total.merge(part) { |_, a, b| a + b }
    end
  end
end
