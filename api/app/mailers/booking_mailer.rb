class BookingMailer < ApplicationMailer
  def confirmation(appointment)
    @appointment = appointment
    @studio = appointment.studio
    zone = ActiveSupport::TimeZone[@studio.timezone] || Time.zone
    @when = appointment.starts_at.in_time_zone(zone).strftime("%d/%m/%Y às %H:%M")
    @cancel_url = "#{MailSettings.web_origin}/cancelar/#{appointment.cancel_token}"
    mail(to: appointment.customer_email, subject: "Horário confirmado no #{@studio.name}")
  end

  def reminder(appointment)
    @appointment = appointment
    @studio = appointment.studio
    zone = ActiveSupport::TimeZone[@studio.timezone] || Time.zone
    @when = appointment.starts_at.in_time_zone(zone).strftime("%d/%m/%Y às %H:%M")
    @cancel_url = "#{MailSettings.web_origin}/cancelar/#{appointment.cancel_token}"
    mail(to: appointment.customer_email, subject: "Lembrete: seu horário no #{@studio.name} é amanhã")
  end
end
