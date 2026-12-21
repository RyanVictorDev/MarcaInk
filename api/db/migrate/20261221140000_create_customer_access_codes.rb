# Código de 6 dígitos que o cliente recebe por e-mail para ver os próprios horários.
class CreateCustomerAccessCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :customer_access_codes do |t|
      t.references :studio, null: false, foreign_key: true
      t.string :email, null: false
      t.string :code_digest, null: false
      t.datetime :expires_at, null: false
      t.integer :attempts, default: 0, null: false
      t.datetime :used_at
      t.timestamps
    end
    add_index :customer_access_codes, [ :studio_id, :email, :created_at ]
  end
end
