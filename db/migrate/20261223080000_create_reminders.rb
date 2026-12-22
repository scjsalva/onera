# frozen_string_literal: true

class CreateReminders < ActiveRecord::Migration[8.1]
  def change
    create_table :reminders do |t|
      t.references :sender, null: false, foreign_key: { to_table: :users }
      t.references :recipient, null: false, foreign_key: { to_table: :users }
      t.references :group, foreign_key: true
      t.bigint :amount_minor, null: false
      t.string :currency_code, null: false
      t.datetime :seen_at
      t.timestamps
    end
    add_index :reminders, %i[recipient_id seen_at]
  end
end
