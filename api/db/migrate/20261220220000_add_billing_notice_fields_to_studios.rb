class AddBillingNoticeFieldsToStudios < ActiveRecord::Migration[8.1]
  def change
    # Quando a cobrança falhou pela primeira vez; conta os dias de tolerância.
    add_column :studios, :past_due_since, :datetime
    # Avisos de cobrança já mandados ao dono, para não repetir.
    add_column :studios, :billing_notices, :jsonb, default: {}, null: false
  end
end
