module Api
  module V1
    module Public
      # Arquivo .ics do agendamento. Vem de um endereço (e não de um download feito na página)
      # porque é assim que o iPhone abre o Calendário, inclusive para quem veio do Instagram.
      class CalendarsController < ApplicationController
        def show
          appointment = Appointment.includes(:studio, :service, :artist).find_by!(cancel_token: params[:token])
          return head :not_found if appointment.status == "cancelled"

          response.headers["Cache-Control"] = "no-store"
          send_data ics(appointment), type: "text/calendar; charset=utf-8", disposition: 'inline; filename="agendamento.ics"'
        end

        private

        def ics(appointment)
          studio = appointment.studio
          title = "#{appointment.service.name} · #{studio.name}"
          details = "Com #{appointment.artist.name}\nPara cancelar: #{MailSettings.web_origin}/cancelar/#{appointment.cancel_token}"
          # ends_at inclui o intervalo do estúdio; para o cliente vale só a duração do serviço.
          ends_at = appointment.starts_at + appointment.service.duration_minutes.minutes

          [
            "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//MarcaInk//Agendamento//PT-BR", "METHOD:PUBLISH",
            "BEGIN:VEVENT",
            "UID:#{appointment.id}@marcaink",
            "DTSTAMP:#{stamp(Time.current)}",
            "DTSTART:#{stamp(appointment.starts_at)}",
            "DTEND:#{stamp(ends_at)}",
            "SUMMARY:#{escape(title)}",
            ("LOCATION:#{escape(studio.address)}" if studio.address.present?),
            "DESCRIPTION:#{escape(details)}",
            *alarm("-PT24H", title), *alarm("-PT2H", title),
            "END:VEVENT", "END:VCALENDAR"
          ].compact.join("\r\n") + "\r\n"
        end

        def alarm(trigger, title)
          [ "BEGIN:VALARM", "TRIGGER:#{trigger}", "ACTION:DISPLAY", "DESCRIPTION:#{escape(title)}", "END:VALARM" ]
        end

        def stamp(time)
          time.utc.strftime("%Y%m%dT%H%M%SZ")
        end

        def escape(text)
          text.to_s.gsub(/[\\;,]/) { |char| "\\#{char}" }.gsub(/\r?\n/, "\\n")
        end
      end
    end
  end
end
