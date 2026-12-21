module Api
  module V1
    class DashboardController < ApplicationController
      include VisibleAppointments

      before_action :authenticate!
      before_action :settle_finished_appointments

      def show
        studio = current_studio
        today = Time.current.in_time_zone(studio.timezone).beginning_of_day..Time.current.in_time_zone(studio.timezone).end_of_day
        week_end = Time.current.in_time_zone(studio.timezone).end_of_week

        appts = studio.appointments.includes(:artist, :service)
        appts = appts.where(artist_id: current_user.id) if current_user.artist?

        zone = ActiveSupport::TimeZone[studio.timezone] || Time.zone
        day_start = zone.now.beginning_of_day
        received = Payment.where(studio_id: studio.id, paid_at: day_start...(day_start + 1.day))
        received = received.where(appointment_id: studio.appointments.where(artist_id: current_user.id).select(:id)) if current_user.artist?
        grouped = received.group(:method).sum(:amount_cents)
        activity = AuditEvent.where(studio_id: studio.id).order(created_at: :desc)
        activity = activity.where(subject_type: "Appointment", subject_id: studio.appointments.where(artist_id: current_user.id).select(:id)) if current_user.artist?

        render json: {
          today_count: appts.where(starts_at: today).where(status: %w[pending confirmed]).count,
          week_count: appts.where(starts_at: Time.current..week_end).where(status: %w[pending confirmed]).count,
          today_cents: grouped.values.sum,
          today_by_method: Payment::METHODS.index_with { |method| grouped[method] || 0 },
          open_quotes: appts.upcoming.where(price_cents: nil).count,
          upcoming: appts.upcoming.order(:starts_at).limit(8).map { |a| appointment_json(a) },
          activity: activity.limit(6).map { |event| { id: event.id, summary: event.summary, created_at: event.created_at } },
          public_booking_url: "/s/#{studio.slug}",
          cancellation_rate: cancellation_rate(appts)
        }
      end

      private

      def appointment_json(a)
        {
          id: a.id,
          starts_at: a.starts_at,
          ends_at: a.ends_at,
          status: a.status,
          price_cents: a.price_cents,
          price_confirmed: a.price_confirmed,
          customer_name: a.customer_name,
          service: a.service.name,
          artist: a.artist.name
        }
      end

      def cancellation_rate(appts)
        total = appts.where("starts_at >= ?", 30.days.ago).count
        return 0 if total.zero?

        cancelled = appts.where("starts_at >= ?", 30.days.ago).where(status: %w[cancelled no_show]).count
        ((cancelled.to_f / total) * 100).round(1)
      end
    end
  end
end
