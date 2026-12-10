# frozen_string_literal: true

# A window becomes a run of days plus the hours it is on each day. The old
# start-to-finish windows don't map onto that, so they are cleared and the
# admin's schedule is entered again.
class MakeKeepAliveWindowsDaily < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM keep_alive_windows"
    remove_index :keep_alive_windows, :ends_at
    remove_column :keep_alive_windows, :starts_at
    remove_column :keep_alive_windows, :ends_at
    change_table :keep_alive_windows, bulk: true do |t|
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.string :opens_at, null: false
      t.string :closes_at, null: false
      t.index :ends_on
    end

    execute <<~SQL
      INSERT INTO keep_alive_windows (starts_on, ends_on, opens_at, closes_at, created_at, updated_at) VALUES
        ('2026-12-10', '2026-12-10', '08:00', '23:00', NOW(), NOW()),
        ('2026-12-11', '2026-12-11', '08:00', '23:00', NOW(), NOW()),
        ('2026-12-20', '2027-01-10', '08:00', '23:00', NOW(), NOW())
    SQL
  end

  def down
    execute "DELETE FROM keep_alive_windows"
    change_table :keep_alive_windows, bulk: true do |t|
      t.remove_index :ends_on
      t.remove :starts_on, :ends_on, :opens_at, :closes_at
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.index :ends_at
    end
  end
end
