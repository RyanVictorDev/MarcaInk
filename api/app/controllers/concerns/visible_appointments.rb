# Tatuador só enxerga as próprias sessões. Dono e responsável veem todas.
module VisibleAppointments
  extend ActiveSupport::Concern

  private

  def visible_appointments
    scope = current_studio.appointments
    scope = scope.where(artist_id: current_user.id) if current_user.artist?
    scope
  end
end
