# frozen_string_literal: true

class CreateKeepAliveWindows < ActiveRecord::Migration[8.1]
  def change
    create_table :keep_alive_windows do |t|
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.string :opens_at, null: false, limit: 5
      t.string :closes_at, null: false, limit: 5
      t.timestamps
    end

    reversible do |dir|
      dir.up do
        execute <<~SQL.squish
          INSERT INTO keep_alive_windows (starts_on, ends_on, opens_at, closes_at, created_at, updated_at) VALUES
            ('2026-12-10', '2026-12-10', '08:00', '23:00', now(), now()),
            ('2026-12-22', '2027-01-10', '07:00', '23:00', now(), now())
        SQL
      end
    end
  end
end
