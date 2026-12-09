# frozen_string_literal: true

class AddHeldAtToExpenses < ActiveRecord::Migration[8.1]
  def change
    add_column :expenses, :held_at, :datetime
    add_reference :expenses, :held_by, foreign_key: { to_table: :users }
  end
end
