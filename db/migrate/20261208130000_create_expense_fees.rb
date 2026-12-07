# frozen_string_literal: true

# Charges on top of an expense - a bank or conversion fee, service charge, VAT,
# a tip. Each is shared like the expense itself or put on one person. The
# fees are already folded into the expense's total, splits and payers; these
# rows say what they were, and fee_minor keeps the part of each payer's amount
# that is fees, so the form can be refilled with what was typed.
class CreateExpenseFees < ActiveRecord::Migration[8.1]
  def change
    create_table :expense_fees do |t|
      t.references :expense, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.string :label, limit: 60
      t.bigint :amount_minor, null: false
      t.integer :position, null: false, default: 0
      t.timestamps
      t.check_constraint "amount_minor > 0", name: "expense_fees_amount_positive"
    end

    add_column :expense_payers, :fee_minor, :bigint, null: false, default: 0
  end
end
