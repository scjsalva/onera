# frozen_string_literal: true

class AddRevokedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :revoked_at, :datetime
  end
end
