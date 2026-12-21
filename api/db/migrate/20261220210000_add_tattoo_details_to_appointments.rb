class AddTattooDetailsToAppointments < ActiveRecord::Migration[8.1]
  def change
    add_column :appointments, :tattoo_placement, :string
    add_column :appointments, :tattoo_size, :string
  end
end
