module Api
  module V1
    # Lista de clientes montada a partir dos agendamentos, agrupando pelo WhatsApp.
    # Tatuador vê só quem já atendeu; dono e responsável veem todos.
    class ClientsController < ApplicationController
      include VisibleAppointments

      before_action :authenticate!

      AWAY_DAYS = 30
      LIMIT = 500

      def index
        now = Time.current
        quoted_now = ActiveRecord::Base.connection.quote(now)
        scope = visible_appointments.where.not(status: "cancelled")
        if (query = params[:q].to_s.strip).present?
          digits = query.gsub(/\D/, "")
          like = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
          scope = digits.length >= 3 ?
            scope.where("customer_name ILIKE ? OR customer_phone LIKE ?", like, "%#{digits}%") :
            scope.where("customer_name ILIKE ?", like)
        end

        rows = scope.group(:customer_phone)
          .order(Arel.sql("MAX(starts_at) DESC"))
          .limit(LIMIT)
          .pluck(
            :customer_phone,
            Arel.sql("(ARRAY_AGG(customer_name ORDER BY starts_at DESC))[1]"),
            Arel.sql("COUNT(*) FILTER (WHERE status = 'completed' OR (status = 'confirmed' AND starts_at < #{quoted_now}))"),
            Arel.sql("MAX(starts_at) FILTER (WHERE starts_at < #{quoted_now} AND status IN ('completed', 'confirmed'))"),
            Arel.sql("MIN(starts_at) FILTER (WHERE starts_at >= #{quoted_now} AND status IN ('pending', 'confirmed'))"),
            Arel.sql("COUNT(*) FILTER (WHERE status = 'no_show')")
          )

        paid = Payment.joins(:appointment)
          .merge(scope.unscope(:order))
          .where(appointments: { customer_phone: rows.map(&:first) })
          .group("appointments.customer_phone")
          .sum(:amount_cents)

        fees = current_studio.appointments.with_open_fee
          .where(customer_phone: rows.map(&:first)).includes(:payments)
          .group_by(&:customer_phone).transform_values { |items| items.sum(&:open_fee_cents) }

        render json: {
          away_days: AWAY_DAYS,
          clients: rows.map do |phone, name, visits, last_visit_at, next_at, no_shows|
            {
              phone: phone,
              name: name,
              visits: visits,
              last_visit_at: last_visit_at,
              next_at: next_at,
              no_shows: no_shows,
              paid_cents: paid[phone] || 0,
              open_fee_cents: fees[phone] || 0,
              away: next_at.nil? && last_visit_at.present? && last_visit_at < now - AWAY_DAYS.days
            }
          end
        }
      end
    end
  end
end
