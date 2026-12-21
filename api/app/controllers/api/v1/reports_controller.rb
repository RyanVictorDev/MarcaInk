module Api
  module V1
    class ReportsController < ApplicationController
      include VisibleAppointments

      before_action :authenticate!
      before_action :settle_finished_appointments

      MAX_SPAN = 366

      def show
        studio = current_studio
        zone = ActiveSupport::TimeZone[studio.timezone] || Time.zone
        from_day, to_day = parse_range(zone)
        start_at = zone.local(from_day.year, from_day.month, from_day.day)
        end_at = zone.local(to_day.year, to_day.month, to_day.day) + 1.day
        scope = Payment.where(studio_id: studio.id, paid_at: start_at...end_at).includes(appointment: [ :service, :artist ])
        if current_user.artist?
          scope = scope.where(appointment_id: studio.appointments.where(artist_id: current_user.id).select(:id))
        end
        rows = scope.order(paid_at: :desc).to_a
        grouped = rows.group_by(&:method).transform_values { |items| items.sum(&:amount_cents) }

        render json: {
          from: from_day.iso8601,
          to: to_day.iso8601,
          on: from_day.iso8601,
          total_cents: rows.sum(&:amount_cents),
          by_method: Payment::METHODS.index_with { |method| grouped[method] || 0 },
          by_artist: by_artist(rows),
          entries: rows.map { |payment| entry_json(payment) }
        }
      end

      private

      def parse_range(zone)
        from = parse_day(params[:from].presence || params[:on], zone)
        to = parse_day(params[:to].presence || params[:from].presence || params[:on], zone)
        from, to = to, from if from > to
        from = to - MAX_SPAN if (to - from).to_i > MAX_SPAN
        [ from, to ]
      end

      def parse_day(raw, zone)
        return zone.today if raw.blank?

        Date.iso8601(raw.to_s)
      rescue ArgumentError, Date::Error
        zone.today
      end

      # Quanto entrou no período por profissional e quanto fica de comissão para cada um.
      def by_artist(rows)
        rows.group_by { |payment| payment.appointment.artist }.map do |artist, payments|
          total = payments.sum(&:amount_cents)
          percent = artist.commission_percent
          {
            artist_id: artist.id,
            artist: artist.name,
            total_cents: total,
            commission_percent: percent,
            commission_cents: percent ? (total * percent / 100.0).round : nil
          }
        end.sort_by { |row| -row[:total_cents] }
      end

      def entry_json(payment)
        appointment = payment.appointment
        {
          id: payment.id,
          paid_at: payment.paid_at,
          amount_cents: payment.amount_cents,
          method: payment.method,
          note: payment.note,
          appointment_id: appointment.id,
          customer_name: appointment.customer_name,
          service: appointment.service.name,
          artist: appointment.artist.name
        }
      end
    end
  end
end
