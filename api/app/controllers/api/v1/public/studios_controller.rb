module Api
  module V1
    module Public
      class StudiosController < ApplicationController
        include Throttled

        MAX_SLOT_DAYS = 31
        MAX_DAYS_AHEAD = 180

        # Operadoras de celular põem muita gente atrás do mesmo IP: o limite segura robô,
        # mas não pode travar uma leva de clientes de verdade.
        throttle to: 300, within: 1.minute, only: :slots, name: "slots"
        throttle to: 40, within: 10.minutes, only: :book, name: "book"
        throttle to: 60, within: 10.minutes, only: %i[cancel cancellation], name: "cancel"

        def show
          studio = Studio.find_by!(slug: params[:slug])
          render json: {
            studio: {
              name: studio.name,
              slug: studio.slug,
              address: studio.address,
              phone: studio.phone,
              instagram: studio.instagram,
              cancellation_policy: studio.cancellation_policy,
              no_show_fee_percent: studio.no_show_fee_percent,
              booking_enabled: studio.subscription_active?,
              # "Meus horários" manda um código por e-mail; sem e-mail configurado, o botão não aparece.
              my_bookings_enabled: MailSettings.configured?,
              email_required: MailSettings.configured?
            },
            services: studio.services.active.order(:name).map { |s| service_json(s) },
            artists: studio.online_artists.sort_by(&:name).map { |a| { id: a.id, name: a.name, color: a.color } }
          }
        end

        def slots
          studio = Studio.find_by!(slug: params[:slug])
          artist = studio.online_artists.find(params[:artist_id])
          service = studio.services.active.find(params[:service_id])
          return render json: { slots: [] } unless studio.subscription_active?

          from, to = slot_range(studio)
          return render json: { error: "Datas inválidas." }, status: :unprocessable_entity unless from

          slots = AvailabilityService.new(studio: studio, artist: artist, service: service, from_date: from, to_date: to).slots
          render json: { slots: slots }
        end

        def book
          studio = Studio.find_by!(slug: params[:slug])
          unless studio.subscription_active?
            return render json: { error: "Estúdio indisponível para agendamento online." }, status: :service_unavailable
          end

          artist = studio.online_artists.find(booking_params[:artist_id])
          service = studio.services.active.find(booking_params[:service_id])
          starts_at = parse_time(booking_params[:starts_at])
          return render json: { error: "Escolha um horário." }, status: :unprocessable_entity unless starts_at

          # Cliente com multa em aberto acerta antes de marcar de novo pelo link.
          phone = ContactValidation.normalize_phone(booking_params[:customer_phone])
          open_fees = phone.present? ? studio.open_fees_for(phone, booking_params[:customer_email]).includes(:payments).to_a : []
          if open_fees.any?
            owed = open_fees.sum(&:open_fee_cents)
            return render json: {
              error: "Você tem uma multa de #{MoneyFormat.brl(owed)} por falta ou cancelamento em cima da hora. Pague para marcar de novo.",
              fee: { amount_cents: owed, pix_key: studio.pix_key, phone: studio.phone }
            }, status: :payment_required
          end

          appointment = BookingService.create_public!(
            studio: studio,
            artist: artist,
            service: service,
            starts_at: starts_at,
            attrs: booking_params.except(:artist_id, :service_id, :starts_at)
          )

          BookingMailer.confirmation(appointment).deliver_later if MailSettings.configured?

          render json: {
            appointment: {
              id: appointment.id,
              starts_at: appointment.starts_at,
              ends_at: appointment.ends_at,
              cancel_token: appointment.cancel_token,
              studio_name: studio.name
            }
          }, status: :created
        rescue BookingService::SlotUnavailable => e
          render json: { error: e.message }, status: :conflict
        end

        # Página de cancelamento: mostra o que vai ser cancelado antes de confirmar.
        def cancellation
          appointment = Appointment.includes(:studio, :service, :artist).find_by!(cancel_token: params[:token])
          studio = appointment.studio
          render json: {
            appointment: {
              starts_at: appointment.starts_at,
              ends_at: appointment.ends_at,
              status: appointment.status,
              customer_name: appointment.customer_name,
              service: appointment.service.name,
              artist: appointment.artist.name,
              studio_name: studio.name,
              studio_slug: studio.slug,
              cancellation_hours: studio.cancellation_hours,
              cancellable: cancellable?(appointment),
              paid_cents: appointment.payments.sum(:amount_cents)
            }
          }
        end

        def cancel
          appointment = Appointment.includes(:studio).find_by!(cancel_token: params[:token])
          studio = appointment.studio
          if appointment.status == "cancelled"
            return render json: { message: "Agendamento já estava cancelado." }
          end
          unless %w[pending confirmed].include?(appointment.status)
            return render json: { error: "Essa sessão não pode mais ser cancelada pelo link." }, status: :unprocessable_entity
          end
          unless cancellable?(appointment)
            return render json: { error: "Prazo de cancelamento expirado. Fale direto com o estúdio." }, status: :unprocessable_entity
          end

          appointment.with_lock do
            appointment.update!(status: "cancelled")
            AuditLogger.record!(
              studio: studio,
              action: "appointment.status",
              subject: appointment,
              summary: "#{appointment.customer_name} cancelou pelo link a sessão de #{AuditLogger.when(appointment.starts_at, studio)}"
            )
          end
          BookingNotifier.call(appointment, kind: "cancellation")
          render json: { message: "Agendamento cancelado." }
        end

        private

        def cancellable?(appointment)
          %w[pending confirmed].include?(appointment.status) &&
            appointment.starts_at >= appointment.studio.cancellation_hours.hours.from_now
        end

        def slot_range(studio)
          zone = ActiveSupport::TimeZone[studio.timezone] || Time.zone
          today = zone.today
          from = params[:from].present? ? Date.iso8601(params[:from].to_s) : today
          to = params[:to].present? ? Date.iso8601(params[:to].to_s) : from + 13.days
          from = today if from < today
          return [ nil, nil ] if to < from || from > today + MAX_DAYS_AHEAD

          to = [ to, from + (MAX_SLOT_DAYS - 1).days, today + MAX_DAYS_AHEAD ].min
          [ from, to ]
        rescue ArgumentError, Date::Error
          [ nil, nil ]
        end

        def parse_time(raw)
          Time.iso8601(raw.to_s).in_time_zone
        rescue ArgumentError, TypeError
          nil
        end

        def booking_params
          params.require(:booking).permit(:artist_id, :service_id, :starts_at, :customer_name, :customer_email, :customer_phone, :notes, :tattoo_placement, :tattoo_size)
        end

        def service_json(s)
          {
            id: s.id,
            name: s.name,
            kind: s.kind,
            duration_minutes: s.duration_minutes,
            price_from_cents: s.price_from_cents
          }
        end
      end
    end
  end
end
