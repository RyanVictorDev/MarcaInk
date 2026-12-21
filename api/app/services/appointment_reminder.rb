# Lembra o cliente do horário um dia antes, por e-mail e, se estiver ligado, pelo WhatsApp.
#
# Roda de tempos em tempos (bin/rails reminders:send). Cada atendimento recebe
# no máximo um lembrete: reminder_sent_at é marcado antes do envio, então duas
# execuções ao mesmo tempo não mandam em dobro.
class AppointmentReminder
  AHEAD = 24.hours
  # Quem marcou em cima da hora já recebeu a confirmação; não precisa de lembrete.
  MIN_NOTICE = 3.hours

  def self.run(now: Time.current, whatsapp: WhatsappCloud.new)
    new(now: now, whatsapp: whatsapp).run
  end

  def initialize(now:, whatsapp:)
    @now = now
    @whatsapp = whatsapp
  end

  def due
    Appointment.joins(:studio)
      .where(status: %w[pending confirmed], reminder_sent_at: nil)
      .where(starts_at: @now..(@now + AHEAD))
      .where("appointments.created_at <= appointments.starts_at - make_interval(secs => ?)", MIN_NOTICE.to_i)
      .includes(:studio, :service, :artist)
  end

  # Devolve quantos lembretes saíram.
  def run
    return 0 unless channels?

    sent = 0
    due.find_each do |appointment|
      next unless appointment.studio.subscription_active?
      next unless claim(appointment)

      if deliver(appointment)
        sent += 1
      else
        appointment.update_column(:reminder_sent_at, nil)
      end
    end
    sent
  end

  private

  def channels?
    MailSettings.configured? || WhatsappCloud.configured?
  end

  def claim(appointment)
    Appointment.where(id: appointment.id, reminder_sent_at: nil).update_all(reminder_sent_at: @now) == 1
  end

  def deliver(appointment)
    by_email = send_email(appointment)
    by_whatsapp = send_whatsapp(appointment)
    by_email || by_whatsapp
  end

  def send_email(appointment)
    return false unless MailSettings.configured? && appointment.customer_email.present?

    BookingMailer.reminder(appointment, @now).deliver_now
    true
  rescue StandardError => error
    Rails.logger.error("Falha no e-mail de lembrete da sessão #{appointment.id}: #{error.class}: #{error.message}")
    false
  end

  def send_whatsapp(appointment)
    return false unless WhatsappCloud.configured? && appointment.customer_phone.present?

    studio = appointment.studio
    zone = ActiveSupport::TimeZone[studio.timezone] || Time.zone
    local = appointment.starts_at.in_time_zone(zone)
    @whatsapp.send_template(
      to: appointment.customer_phone,
      template: WhatsappCloud.reminder_template,
      # {{1}} nome, {{2}} lugar, {{3}} serviço, {{4}} dia, {{5}} hora
      params: [
        appointment.customer_name.split.first,
        studio.name,
        appointment.service.name,
        local.strftime("%d/%m"),
        local.strftime("%H:%M")
      ]
    )
  end
end
