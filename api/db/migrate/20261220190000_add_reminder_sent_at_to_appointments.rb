class AddReminderSentAtToAppointments < ActiveRecord::Migration[8.1]
  def change
    add_column :appointments, :reminder_sent_at, :datetime
    add_index :appointments, :starts_at, where: "reminder_sent_at IS NULL AND status IN ('pending', 'confirmed')",
      name: "index_appointments_awaiting_reminder"
  end
end
