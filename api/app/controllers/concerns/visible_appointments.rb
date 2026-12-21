# Tatuador só enxerga as próprias sessões. Dono e responsável veem todas.
module VisibleAppointments
  extend ActiveSupport::Concern

  private

  def visible_appointments
    settle_finished_appointments
    scope = current_studio.appointments
    scope = scope.where(artist_id: current_user.id) if current_user.artist?
    scope
  end

  # Dá baixa no que já passou antes de mostrar agenda, clientes ou caixa.
  def settle_finished_appointments
    return if @finished_settled

    @finished_settled = true
    AutoCompletion.run(studio: current_studio)
  end
end
