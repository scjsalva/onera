# frozen_string_literal: true

# The expenses a payment was for, by date, both ends inclusive. Optional: a
# payment towards the whole balance covers no particular dates.
class AddCoveredDatesToSettlements < ActiveRecord::Migration[8.1]
  def change
    add_column :settlements, :covers_from, :date
    add_column :settlements, :covers_to, :date
    add_check_constraint :settlements,
                         "(covers_from IS NULL) = (covers_to IS NULL) AND (covers_from IS NULL OR covers_from <= covers_to)",
                         name: "settlements_covered_dates_valid"
  end
end
