class AddBillingFieldsToStudios < ActiveRecord::Migration[8.1]
  def change
    # Plano escolhido no checkout, aplicado só quando o pagamento é confirmado.
    add_column :studios, :pending_plan, :string
    add_column :studios, :abacate_customer_id, :string
    add_column :studios, :abacate_checkout_id, :string
    add_column :studios, :current_period_end, :date
    add_index :studios, :abacate_subscription_id, unique: true, where: "abacate_subscription_id IS NOT NULL"
    add_index :studios, :abacate_checkout_id, unique: true, where: "abacate_checkout_id IS NOT NULL"
  end
end
