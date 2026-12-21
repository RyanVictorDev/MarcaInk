class AddAutoCompletionAndNoShowFee < ActiveRecord::Migration[8.1]
  def change
    # Baixa automática: horário que já passou vira concluído sozinho. O dono liga se quiser.
    add_column :studios, :auto_complete, :boolean, default: false, null: false
    # Forma de pagamento lançada junto com a baixa automática (nil = só marca como concluído).
    add_column :studios, :auto_payment_method, :string
    # Multa por falta, em % do valor do atendimento (0 = desligada).
    add_column :studios, :no_show_fee_percent, :integer, default: 0, null: false
    add_column :studios, :pix_key, :string
    # Dia (no fuso da barbearia) em que saiu o e-mail para conferir as baixas automáticas.
    add_column :studios, :auto_digest_sent_on, :date

    add_column :appointments, :auto_completed_at, :datetime
    add_column :appointments, :fee_cents, :integer
    add_index :appointments, [ :studio_id, :customer_phone ], where: "fee_cents > 0", name: "index_appointments_with_fee"

    add_column :payments, :automatic, :boolean, default: false, null: false
    # Quando o dono conferiu o lançamento automático (nil = falta conferir).
    add_column :payments, :reviewed_at, :datetime
  end
end
