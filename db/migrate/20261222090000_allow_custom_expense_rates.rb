# frozen_string_literal: true

class AllowCustomExpenseRates < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :expenses, "rate_source IN ('indicative','locked','native')",
                            name: "expenses_rate_source_valid"
    add_check_constraint :expenses, "rate_source IN ('indicative','custom','locked','native')",
                         name: "expenses_rate_source_valid"
  end
end
