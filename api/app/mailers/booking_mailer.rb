class BookingMailer < ApplicationMailer
  def confirmation(appointment)
    @appointment = appointment
    @studio = appointment.studio
    zone = ActiveSupport::TimeZone[@studio.timezone] || Time.zone
    @when = appointment.starts_at.in_time_zone(zone).strftime("%d/%m/%Y às %H:%M")
    @cancel_url = "#{MailSettings.web_origin}/cancelar/#{appointment.cancel_token}"
    mail(to: appointment.customer_email, subject: "Horário confirmado no #{@studio.name}")
  end

  def reminder(appointment, now = Time.current)
    @studio_phone = self.class.display_phone(appointment.studio.phone)
    @appointment = appointment
    @studio = appointment.studio
    zone = ActiveSupport::TimeZone[@studio.timezone] || Time.zone
    @when = appointment.starts_at.in_time_zone(zone).strftime("%d/%m/%Y às %H:%M")
    @cancel_url = "#{MailSettings.web_origin}/cancelar/#{appointment.cancel_token}"
    @day_word = appointment.starts_at.in_time_zone(zone).to_date == now.in_time_zone(zone).to_date ? "hoje" : "amanhã"
    @can_cancel = now < appointment.starts_at - @studio.cancellation_hours.hours
    mail(to: appointment.customer_email, subject: "Lembrete: sua sessão no #{@studio.name} é #{@day_word}")
  end

  def cancelled_by_studio(appointment)
    setup(appointment)
    @booking_url = "#{MailSettings.web_origin}/s/#{@studio.slug}"
    mail(to: appointment.customer_email, subject: "Sua sessão foi cancelada · #{@studio.name}")
  end

  def rescheduled(appointment)
    setup(appointment)
    mail(to: appointment.customer_email, subject: "Sua sessão mudou de horário · #{@studio.name}")
  end

  def access_code(studio, email, code)
    @studio = studio
    @code = code
    mail(to: email, subject: "Seu código: #{code} · #{studio.name}")
  end

  def fee_charged(appointment)
    setup(appointment)
    @fee = MoneyFormat.brl(appointment.fee_cents)
    mail(to: appointment.customer_email, subject: "Multa por #{appointment.status == "no_show" ? "falta" : "cancelamento"} · #{@studio.name}")
  end

  private

  def setup(appointment)
    @appointment = appointment
    @studio = appointment.studio
    zone = ActiveSupport::TimeZone[@studio.timezone] || Time.zone
    @when = appointment.starts_at.in_time_zone(zone).strftime("%d/%m/%Y às %H:%M")
    @cancel_url = "#{MailSettings.web_origin}/cancelar/#{appointment.cancel_token}"
    @studio_phone = self.class.display_phone(@studio.phone)
  end

  public

  # 85988887777 vira (85) 98888-7777.
  def self.display_phone(raw)
    digits = raw.to_s.gsub(/\D/, "")
    digits = digits[2..] if digits.start_with?("55") && digits.length > 11
    case digits.length
    when 11 then "(#{digits[0, 2]}) #{digits[2, 5]}-#{digits[7, 4]}"
    when 10 then "(#{digits[0, 2]}) #{digits[2, 4]}-#{digits[6, 4]}"
    else raw.to_s
    end
  end
end
