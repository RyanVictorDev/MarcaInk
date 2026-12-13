class AddSessionMoneyAndAudit < ActiveRecord::Migration[8.1]
  def change
    change_column_null :appointments, :customer_email, true
    add_column :appointments, :price_cents, :integer
    add_column :appointments, :price_confirmed, :boolean, null: false, default: false

    reversible do |dir|
      dir.up do
        execute <<~SQL.squish
          UPDATE appointments
          SET price_cents = services.price_from_cents
          FROM services
          WHERE appointments.service_id = services.id
            AND services.price_from_cents > 0
            AND appointments.price_cents IS NULL
        SQL
      end
    end

    create_table :payments do |t|
      t.references :studio, null: false, foreign_key: true
      t.references :appointment, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.integer :amount_cents, null: false
      t.string :method, null: false
      t.string :note
      t.datetime :paid_at, null: false
      t.timestamps
    end
    add_index :payments, [ :studio_id, :paid_at ]
    add_check_constraint :payments, "amount_cents >= 0 AND amount_cents < 100000000", name: "payments_amount_range"
    add_check_constraint :payments, "method IN ('pix', 'cash', 'credit', 'debit', 'other')", name: "payments_method"

    create_table :audit_events do |t|
      t.references :studio, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.string :action, null: false
      t.string :subject_type, null: false
      t.bigint :subject_id, null: false
      t.text :summary, null: false
      t.jsonb :metadata, null: false, default: {}
      t.datetime :created_at, null: false
    end
    add_index :audit_events, [ :studio_id, :created_at ]
    add_index :audit_events, [ :subject_type, :subject_id, :created_at ], name: "index_audit_events_on_subject"
  end
end
