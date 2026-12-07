# frozen_string_literal: true

# Pictures of a payment made outside the app - a bank or e-wallet receipt.
# Kept in Postgres rather than on disk: the host's disk is wiped on every
# deploy, and the browser shrinks each picture to a few hundred kilobytes
# before it is sent, so the database copes and there is nothing else to run.
class CreatePaymentProofs < ActiveRecord::Migration[8.1]
  def change
    create_table :payment_proofs do |t|
      t.references :settlement, null: false, foreign_key: true
      t.references :uploaded_by, foreign_key: { to_table: :users }
      t.string :filename, null: false
      t.string :content_type, null: false
      t.integer :byte_size, null: false
      t.binary :data, null: false
      t.timestamps
    end
  end
end
