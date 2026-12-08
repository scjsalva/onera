# frozen_string_literal: true

module WithdrawalsHelper
  def withdrawal_rate(withdrawal)
    "1 #{withdrawal.to_currency_code} = #{withdrawal.rate.round(4).to_s('F')} #{withdrawal.from_currency_code}"
  end
end
