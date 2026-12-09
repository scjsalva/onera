# frozen_string_literal: true

# Windows become one stretch of time, from a moment to a moment, instead of
# the same hours on each of a run of days. The switch now turns keep-awake on
# rather than suspending it, so the old suspend/resume records mean nothing.
class ChangeKeepAliveWindowsToTimes < ActiveRecord::Migration[8.1]
  def up
    add_column :keep_alive_windows, :starts_at, :datetime
    add_column :keep_alive_windows, :ends_at, :datetime
    execute <<~SQL.squish
      UPDATE keep_alive_windows SET
        starts_at = ((starts_on + opens_at::time) AT TIME ZONE 'Asia/Manila') AT TIME ZONE 'UTC',
        ends_at = ((ends_on + closes_at::time) AT TIME ZONE 'Asia/Manila') AT TIME ZONE 'UTC'
    SQL
    change_column_null :keep_alive_windows, :starts_at, false
    change_column_null :keep_alive_windows, :ends_at, false
    remove_column :keep_alive_windows, :starts_on
    remove_column :keep_alive_windows, :ends_on
    remove_column :keep_alive_windows, :opens_at
    remove_column :keep_alive_windows, :closes_at
    add_index :keep_alive_windows, :ends_at

    execute "DELETE FROM keep_alive_events WHERE kind IN ('suspended', 'resumed')"
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
