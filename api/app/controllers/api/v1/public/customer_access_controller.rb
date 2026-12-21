module Api
  module V1
    module Public
      # "Meus horários": o cliente digita o WhatsApp ou o e-mail, recebe um código
      # no e-mail usado no agendamento e vê os horários dele neste estúdio.
      # Sem senha e sem cadastro.
      class CustomerAccessController < ApplicationController
        include Throttled

        SESSION_TTL = 2.hours

        throttle to: 5, within: 10.minutes, only: :request_code, name: "access_request"
        throttle to: 15, within: 10.minutes, only: :verify, name: "access_verify"

        def request_code
          studio = Studio.find_by!(slug: params[:slug])
          unless MailSettings.configured?
            return render json: { error: "Consulta de horários indisponível no momento. Fale com o estúdio." }, status: :service_unavailable
          end

          email = email_for(studio, params[:contact])
          if email
            _record, code = CustomerAccessCode.issue!(studio: studio, email: email)
            BookingMailer.access_code(studio, email, code).deliver_later
          end
          # Mesma resposta exista ou não: ninguém descobre se um número tem horário aqui.
          render json: { message: "Se esse contato tiver horário marcado aqui, mandamos um código para o e-mail usado no agendamento." }
        end

        def verify
          studio = Studio.find_by!(slug: params[:slug])
          email = email_for(studio, params[:contact])
          record = email && CustomerAccessCode.where(studio: studio, email: email, used_at: nil).order(created_at: :desc).first
          unless record&.redeem!(params[:code])
            return render json: { error: "Código inválido ou vencido. Peça um novo." }, status: :unprocessable_entity
          end

          token = verifier.generate({ "studio_id" => studio.id, "email" => email }, expires_in: SESSION_TTL, purpose: :customer_access)
          render json: { token: token }
        end

        def appointments
          studio = Studio.find_by!(slug: params[:slug])
          data = verifier.verified(request.headers["X-Customer-Token"].to_s, purpose: :customer_access)
          unless data && data["studio_id"] == studio.id
            return render json: { error: "Sua sessão acabou. Peça um novo código." }, status: :unauthorized
          end

          scope = customer_scope(studio, data["email"]).includes(:service, :artist, :payments)
          upcoming = scope.where(status: %w[pending confirmed]).where("starts_at >= ?", Time.current).order(:starts_at)
          past = scope.where("starts_at < ?", Time.current).order(starts_at: :desc).limit(5)
          fees = studio.appointments.with_open_fee.merge(customer_scope(studio, data["email"])).includes(:payments)
          render json: {
            name: scope.order(starts_at: :desc).pick(:customer_name),
            upcoming: upcoming.map { |appointment| row(appointment, studio) },
            past: past.map { |appointment| row(appointment, studio) },
            open_fee_cents: fees.sum(&:open_fee_cents),
            pix_key: studio.pix_key
          }
        end

        private

        def verifier
          Rails.application.message_verifier(:customer_access)
        end

        # O e-mail para onde vai o código: o digitado, ou o do agendamento mais
        # recente com aquele WhatsApp. Só vale se houver horário neste estúdio.
        def email_for(studio, raw)
          contact = raw.to_s.strip
          if contact.include?("@")
            email = contact.downcase
            studio.appointments.where("LOWER(customer_email) = ?", email).exists? ? email : nil
          else
            phone = ContactValidation.normalize_phone(contact)
            return nil unless phone.match?(/\A\d{10,11}\z/)

            studio.appointments.where(customer_phone: phone).where.not(customer_email: [ nil, "" ])
              .order(starts_at: :desc).pick(:customer_email)&.downcase
          end
        end

        # Tudo o que foi marcado com esse e-mail ou com os WhatsApps usados junto com ele.
        def customer_scope(studio, email)
          phones = studio.appointments.where("LOWER(customer_email) = ?", email).distinct.pluck(:customer_phone)
          studio.appointments.where("LOWER(customer_email) = ? OR customer_phone IN (?)", email, phones.presence || [ "" ])
        end

        def row(appointment, studio)
          {
            starts_at: appointment.starts_at,
            status: appointment.status,
            service: appointment.service.name,
            artist: appointment.artist.name,
            price_cents: appointment.price_cents,
            cancel_token: appointment.cancel_token,
            cancellable: appointment.status.in?(%w[pending confirmed]) && Time.current < appointment.starts_at - studio.cancellation_hours.hours,
            open_fee_cents: appointment.open_fee_cents
          }
        end
      end
    end
  end
end
