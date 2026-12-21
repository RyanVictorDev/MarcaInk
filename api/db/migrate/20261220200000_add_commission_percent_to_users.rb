class AddCommissionPercentToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :commission_percent, :integer
    add_check_constraint :users, "commission_percent IS NULL OR (commission_percent >= 0 AND commission_percent <= 100)",
      name: "users_commission_percent_range"
  end
end
