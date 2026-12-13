module Api
  module V1
    class PaymentsController < ApplicationController
      before_action :authenticate!

      def create
        appointment = visible_appointments.includes(:artist, :service, :payments).find(params[:appointment_id])
        payload = params.require(:payment)
        method = payload[:method].to_s
        unless Payment::METHODS.include?(method)
          payment = appointment.payments.new
          payment.errors.add(:base, "Escolha como o cliente pagou.")
          raise ActiveRecord::RecordInvalid, payment
        end

        payment = appointment.payments.create!(
          studio: current_studio,
          user: current_user,
          amount_cents: cents(payload[:amount_cents]),
          method: method,
          note: payload[:note],
          paid_at: Time.current
        )
        AuditLogger.record!(
          studio: current_studio,
          user: current_user,
          action: "payment.recorded",
          subject: appointment,
          summary: "#{current_user.name} registrou #{MoneyFormat.brl(payment.amount_cents)} no #{Payment.label(method)}",
          metadata: { payment_id: payment.id, amount_cents: payment.amount_cents, method: method }
        )
        appointment.payments.reset
        render json: { appointment: detail_json(appointment) }, status: :created
      end

      def update
        appointment = visible_appointments.includes(:artist, :service, :payments).find(params[:appointment_id])
        payment = appointment.payments.find(params[:id])
        before = { amount_cents: payment.amount_cents, method: payment.method, paid_at: payment.paid_at }
        payload = params.require(:payment)
        method = payload[:method].to_s
        unless Payment::METHODS.include?(method)
          payment.errors.add(:base, "Escolha como o cliente pagou.")
          raise ActiveRecord::RecordInvalid, payment
        end

        payment.amount_cents = positive_cents(payload[:amount_cents])
        payment.method = method
        payment.note = payload[:note]
        shift_day(payment, payload[:paid_on]) if payload.key?(:paid_on)
        payment.save!
        AuditLogger.record!(
          studio: current_studio,
          user: current_user,
          action: "payment.updated",
          subject: appointment,
          summary: correction_summary(before, payment),
          metadata: { payment_id: payment.id, amount_cents: payment.amount_cents, method: method }
        )
        appointment.payments.reset
        render json: { appointment: detail_json(appointment) }
      end

      def destroy
        appointment = visible_appointments.includes(:artist, :service, :payments).find(params[:appointment_id])
        payment = appointment.payments.find(params[:id])
        AuditLogger.record!(
          studio: current_studio,
          user: current_user,
          action: "payment.removed",
          subject: appointment,
          summary: "#{current_user.name} removeu a entrada de #{MoneyFormat.brl(payment.amount_cents)} no #{Payment.label(payment.method)}",
          metadata: { payment_id: payment.id, amount_cents: payment.amount_cents, method: payment.method }
        )
        payment.destroy!
        appointment.payments.reset
        render json: { appointment: detail_json(appointment) }
      end

      private

      def visible_appointments
        scope = current_studio.appointments
        scope = scope.where(artist_id: current_user.id) if current_user.artist?
        scope
      end

      def positive_cents(raw)
        value = cents(raw)
        return value if value.positive?

        record = Payment.new
        record.errors.add(:base, "Informe o valor que entrou.")
        raise ActiveRecord::RecordInvalid, record
      end

      def shift_day(payment, raw)
        date = Date.iso8601(raw.to_s)
        zone = studio_zone
        local = payment.paid_at.in_time_zone(zone)
        payment.paid_at = zone.local(date.year, date.month, date.day, local.hour, local.min, local.sec)
      rescue ArgumentError, Date::Error
        payment.errors.add(:base, "Escolha o dia da entrada.")
        raise ActiveRecord::RecordInvalid, payment
      end

      def studio_zone
        ActiveSupport::TimeZone[current_studio.timezone] || Time.zone
      end

      def correction_summary(before, payment)
        changes = []
        if before[:amount_cents] != payment.amount_cents || before[:method] != payment.method
          changes << "de #{MoneyFormat.brl(before[:amount_cents])} no #{Payment.label(before[:method])} para #{MoneyFormat.brl(payment.amount_cents)} no #{Payment.label(payment.method)}"
        end
        zone = studio_zone
        old_day = before[:paid_at].in_time_zone(zone).to_date
        new_day = payment.paid_at.in_time_zone(zone).to_date
        changes << "do dia #{old_day.strftime('%d/%m')} para #{new_day.strftime('%d/%m')}" if old_day != new_day
        return "#{current_user.name} ajustou a observação da entrada de #{MoneyFormat.brl(payment.amount_cents)}" if changes.empty?

        "#{current_user.name} corrigiu a entrada #{changes.join(' e ')}"
      end

      def cents(raw)
        value = Integer(raw)
        if value.negative? || value >= 100_000_000
          record = Payment.new
          record.errors.add(:base, "Informe o valor que entrou.")
          raise ActiveRecord::RecordInvalid, record
        end
        value
      rescue ArgumentError, TypeError
        record = Payment.new
        record.errors.add(:base, "Informe o valor que entrou.")
        raise ActiveRecord::RecordInvalid, record
      end

      def detail_json(appointment)
        paid = appointment.payments.sum(&:amount_cents)
        appointment.as_json(only: %i[id starts_at ends_at status source customer_name customer_email customer_phone notes cancel_token price_cents price_confirmed]).merge(
          artist: { id: appointment.artist_id, name: appointment.artist.name },
          service: { id: appointment.service_id, name: appointment.service.name, duration_minutes: appointment.service.duration_minutes, price_from_cents: appointment.service.price_from_cents },
          paid_cents: paid,
          payments: appointment.payments.sort_by(&:paid_at).map { |item|
            { id: item.id, amount_cents: item.amount_cents, method: item.method, note: item.note, paid_at: item.paid_at, recorded_by: item.user&.name }
          },
          audits: AuditEvent.where(subject_type: "Appointment", subject_id: appointment.id).order(created_at: :desc).limit(20).map { |event|
            { id: event.id, summary: event.summary, created_at: event.created_at, actor: event.user&.name }
          }
        )
      end
    end
  end
end
