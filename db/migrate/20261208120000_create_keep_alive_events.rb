# frozen_string_literal: true

# What kept the app awake, and when it woke: boots, its own pings, and the
# external cron's. Pruned after 60 days.
class CreateKeepAliveEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :keep_alive_events do |t|
      t.string :kind, null: false
      t.boolean :ok, null: false, default: true
      t.integer :status
      t.integer :duration_ms
      t.string :detail
      t.datetime :created_at, null: false
    end
    add_index :keep_alive_events, :created_at
  end
end
