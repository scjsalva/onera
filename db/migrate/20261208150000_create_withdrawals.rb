# frozen_string_literal: true

# Cash taken out abroad: so much of one currency out of an account, so much of
# another in hand. It moves nobody's balance. It records the rate the money
# actually got - which settle-up suggests in place of the reference rate - and,
# when it came out of a shared fund, what the fund now holds in each currency.
class CreateWithdrawals < ActiveRecord::Migration[8.1]
  def change
    create_table :withdrawals do |t|
      t.references :group, null: false, foreign_key: true
      t.references :fund, foreign_key: true
      t.references :withdrawn_by, null: false, foreign_key: { to_table: :users }
      t.references :created_by, foreign_key: { to_table: :users }
      t.string :from_currency_code, limit: 3, null: false
      t.bigint :from_amount_minor, null: false
      t.string :to_currency_code, limit: 3, null: false
      t.bigint :to_amount_minor, null: false
      t.date :withdrawn_on, null: false
      t.timestamps
      t.check_constraint "from_amount_minor > 0 AND to_amount_minor > 0", name: "withdrawals_amounts_positive"
      t.check_constraint "from_currency_code <> to_currency_code", name: "withdrawals_currencies_differ"
    end
    add_foreign_key :withdrawals, :currencies, column: :from_currency_code, primary_key: :code
    add_foreign_key :withdrawals, :currencies, column: :to_currency_code, primary_key: :code
  end
end
