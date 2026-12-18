class BookingNotifier
  def self.call(appointment, kind: "booking")
    studio = appointment.studio
    artist = appointment.artist
    recipients = studio.users.where(role: "owner", active: true).to_a
    recipients << artist if artist&.active?
    recipients.uniq(&:id).each do |user|
      Notification.create!(
        studio: studio,
        user: user,
        appointment: appointment,
        kind: kind
      )
    end
  rescue StandardError => error
    Rails.logger.error("Falha ao avisar a equipe sobre a sessão #{appointment.id}: #{error.class}: #{error.message}")
  end
end
