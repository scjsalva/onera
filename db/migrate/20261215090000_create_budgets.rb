# frozen_string_literal: true

class CreateBudgets < ActiveRecord::Migration[8.1]
  def change
    create_table :budgets do |t|
      t.string :name, null: false
      t.references :owner, foreign_key: { to_table: :users }
      t.references :group, foreign_key: true, index: { unique: true }
      t.string :currency_code, limit: 3, null: false
      t.date :starts_on, null: false
      t.date :ends_on
      t.string :repeat_unit
      t.integer :repeat_every, null: false, default: 1
      t.timestamps
      t.check_constraint "(owner_id IS NULL) <> (group_id IS NULL)", name: "budgets_owner_or_group"
    end
    add_foreign_key :budgets, :currencies, column: :currency_code, primary_key: :code

    create_table :budget_members do |t|
      t.references :budget, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.bigint :limit_minor, null: false
      t.timestamps
      t.index %i[budget_id user_id], unique: true
      t.check_constraint "limit_minor > 0", name: "budget_members_limit_positive"
    end

    create_table :budget_tags do |t|
      t.references :budget, null: false, foreign_key: true
      t.references :expense, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.timestamps
      t.index %i[budget_id expense_id user_id], unique: true
    end

    add_column :expenses, :budget_excluded, :boolean, null: false, default: false
  end
end
