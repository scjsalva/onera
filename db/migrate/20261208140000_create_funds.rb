# frozen_string_literal: true

# A group's shared fund: money everyone pays into and the group spends from,
# physically held by one member. Its ledger identity is a user row flagged as
# a fund account and made a member of the group, so expenses, payments and
# balances all work for it unchanged. It can never sign in or be picked as a
# person.
class CreateFunds < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :fund_account, :boolean, null: false, default: false

    create_table :funds do |t|
      t.references :group, null: false, foreign_key: true, index: { unique: true }
      t.references :account, null: false, foreign_key: { to_table: :users }, index: { unique: true }
      t.references :holder, null: false, foreign_key: { to_table: :users }
      t.timestamps
    end
  end
end
