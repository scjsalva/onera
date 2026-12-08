# frozen_string_literal: true

# Charges on a shared fund itself - an ATM fee, the bank's fee for the
# withdrawal, anything else the fund's cash went on that wasn't spending. One
# on a person becomes an expense the fund paid, on them, straight away. A
# shared one waits until it is shared out, then goes in proportion to what each
# person has spent from the fund; expense_id is the expense it became.
class CreateFundFees < ActiveRecord::Migration[8.1]
  def change
    create_table :fund_fees do |t|
      t.references :fund, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.references :expense, foreign_key: true
      t.references :created_by, foreign_key: { to_table: :users }
      t.string :label, limit: 60
      t.string :currency_code, limit: 3, null: false
      t.bigint :amount_minor, null: false
      t.date :incurred_on, null: false
      t.timestamps
      t.check_constraint "amount_minor > 0", name: "fund_fees_amount_positive"
    end
    add_foreign_key :fund_fees, :currencies, column: :currency_code, primary_key: :code
  end
end
