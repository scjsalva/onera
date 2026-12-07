# frozen_string_literal: true

# One expense paid over several months. Every installment is an ordinary
# expense row written up front, so nothing depends on the server being awake
# on the day one falls due. The plan keeps what was typed in, so editing it
# regenerates the installments from the same inputs.
class CreateInstallmentPlans < ActiveRecord::Migration[8.1]
  def change
    create_table :installment_plans do |t|
      t.integer :terms, null: false
      t.date :start_on, null: false
      t.jsonb :inputs, null: false, default: {}
      t.timestamps
    end
    add_check_constraint :installment_plans, "terms BETWEEN 2 AND 120", name: "installment_plans_terms_range"

    add_reference :expenses, :installment_plan, foreign_key: true
    add_column :expenses, :installment_number, :integer
    add_index :expenses, %i[installment_plan_id installment_number], unique: true
    add_check_constraint :expenses, "(installment_plan_id IS NULL) = (installment_number IS NULL)",
                         name: "expenses_installment_complete"
  end
end
