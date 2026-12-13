module Api
  module V1
    class AppointmentsController < ApplicationController
      before_action :authenticate!

      PER_PAGE = 20
      PERIODS = %w[upcoming past all].freeze
      STATUSES = %w[pending confirmed completed cancelled no_show].freeze

      def index
        scope = filtered_appointments
        total = scope.count
        page = page_number(total)
        rows = scope.includes(:artist, :service, :payments).order(starts_at: sort_direction).offset((page - 1) * PER_PAGE).limit(PER_PAGE)
        render json: {
          appointments: rows.map { |appointment| appointment_json(appointment) },
          page: page,
          per_page: PER_PAGE,
          total: total,
          total_pages: (total.to_f / PER_PAGE).ceil,
          artists: artist_options
        }
      end

      def show
        appointment = visible_appointments.includes(:artist, :service, :payments).find(params[:id])
        render json: { appointment: appointment_json(appointment, detail: true) }
      end

      def create
        payload = params.require(:appointment)
        payload[:artist_id] = current_user.id if current_user.artist?
        artist = current_studio.users.find(payload[:artist_id])
        service = current_studio.services.find(payload[:service_id])
        starts = Time.zone.parse(payload[:starts_at].to_s)
        if starts.nil?
          appointment = current_studio.appointments.new
          appointment.errors.add(:base, "Escolha o dia e o horário.")
          raise ActiveRecord::RecordInvalid, appointment
        end
        ends = starts + service.duration_minutes.minutes + current_studio.buffer_minutes.minutes
        conflicts = Appointment.conflicts_for(studio: current_studio, artist_id: artist.id, starts_at: starts, ends_at: ends).includes(:service)
        unless ActiveModel::Type::Boolean.new.cast(params[:confirm_overlap]) || conflicts.none?
          return render json: { error: "Esse horário já tem sessão.", overlaps: conflicts.map { |item| overlap_json(item) } }, status: :conflict
        end

        source = payload[:source] == "encaixe" ? "encaixe" : "manual"
        appointment = current_studio.appointments.new(
          artist: artist,
          service: service,
          customer_name: payload[:customer_name],
          customer_email: payload[:customer_email],
          customer_phone: payload[:customer_phone],
          notes: payload[:notes],
          starts_at: starts,
          ends_at: ends,
          source: source,
          status: "confirmed"
        )
        if payload.key?(:price_cents)
          appointment.price_specified = true
          appointment.price_cents = parse_cents(payload[:price_cents])
        end
        appointment.save!
        AuditLogger.record!(
          studio: current_studio,
          user: current_user,
          action: "appointment.created",
          subject: appointment,
          summary: "#{current_user.name} #{source == "encaixe" ? "encaixou" : "lançou"} #{appointment.customer_name} · #{service.name} · #{AuditLogger.when(starts, current_studio)}"
        )
        render json: { appointment: appointment_json(appointment, detail: true) }, status: :created
      end

      def update
        appointment = visible_appointments.includes(:artist, :service, :payments).find(params[:id])
        payload = params.require(:appointment)
        before = {
          status: appointment.status,
          price_cents: appointment.price_cents,
          price_confirmed: appointment.price_confirmed,
          starts_at: appointment.starts_at
        }

        appointment.price_cents = parse_cents(payload[:price_cents]) if payload.key?(:price_cents)
        appointment.notes = payload[:notes].to_s.strip.presence if payload.key?(:notes)
        if payload[:status].present?
          unless STATUSES.include?(payload[:status])
            appointment.errors.add(:base, "Status inválido.")
            raise ActiveRecord::RecordInvalid, appointment
          end
          appointment.status = payload[:status]
        end
        if payload[:starts_at].present?
          starts = Time.zone.parse(payload[:starts_at].to_s)
          if starts.nil?
            appointment.errors.add(:base, "Horário inválido.")
            raise ActiveRecord::RecordInvalid, appointment
          end
          appointment.starts_at = starts
          appointment.ends_at = starts + appointment.service.duration_minutes.minutes + current_studio.buffer_minutes.minutes
        end

        if ActiveModel::Type::Boolean.new.cast(payload[:price_confirmed])
          appointment.price_confirmed = true
        elsif payload.key?(:price_cents) && appointment.price_cents != before[:price_cents]
          appointment.price_confirmed = false
        end

        if appointment.status == "completed" && appointment.price_cents.nil?
          appointment.errors.add(:base, "Defina o valor da sessão antes de concluir.")
          raise ActiveRecord::RecordInvalid, appointment
        end
        if appointment.price_confirmed && appointment.price_cents.nil?
          appointment.errors.add(:base, "Informe o valor para confirmar.")
          raise ActiveRecord::RecordInvalid, appointment
        end
        if %w[completed cancelled no_show].include?(before[:status]) && (payload.key?(:price_cents) || payload.key?(:price_confirmed))
          appointment.errors.add(:base, "Só dá para alterar o valor com a sessão confirmada.")
          raise ActiveRecord::RecordInvalid, appointment
        end

        appointment.save!
        write_audits(appointment, before)
        render json: { appointment: appointment_json(appointment, detail: true) }
      end

      private

      def visible_appointments
        scope = current_studio.appointments
        scope = scope.where(artist_id: current_user.id) if current_user.artist?
        scope
      end

      def filtered_appointments
        scope = visible_appointments
        scope = scope.where(status: params[:status]) if STATUSES.include?(params[:status])
        scope = scope.where(artist_id: params[:artist_id]) if current_user.manager? && params[:artist_id].present?
        scope = case period
        when "past" then scope.where(starts_at: ...Time.current)
        when "all" then scope
        else scope.where(starts_at: Time.current..)
        end
        scope = on_day(scope)
        query = params[:q].to_s.strip.first(80)
        if query.present?
          term = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
          scope = scope.where("customer_name ILIKE ?", term)
        end
        scope
      end

      def period
        PERIODS.include?(params[:period]) ? params[:period] : "upcoming"
      end

      def sort_direction
        chosen_day || period == "upcoming" ? :asc : :desc
      end

      def chosen_day
        raw = params[:on].to_s
        return nil unless raw.match?(/\A\d{4}-\d{2}-\d{2}\z/)

        Date.iso8601(raw)
      rescue Date::Error
        nil
      end

      def on_day(scope)
        day = chosen_day
        return scope unless day

        zone = ActiveSupport::TimeZone[current_studio.timezone] || Time.zone
        start_t = zone.local(day.year, day.month, day.day)
        scope.where(starts_at: start_t...(start_t + 1.day))
      end

      def page_number(total)
        page = params[:page].to_i
        page = 1 if page < 1
        pages = (total.to_f / PER_PAGE).ceil
        return 1 if pages.zero?
        [ page, pages ].min
      end

      def artist_options
        return [] unless current_user.manager?

        current_studio.users.where(id: visible_appointments.select(:artist_id)).order(:name).map do |user|
          { id: user.id, name: user.name }
        end
      end

      def parse_cents(raw)
        return nil if raw.nil? || raw == ""

        Integer(raw)
      rescue ArgumentError, TypeError
        record = current_studio.appointments.new
        record.errors.add(:base, "Informe o valor em reais, como 450 ou 450,00.")
        raise ActiveRecord::RecordInvalid, record
      end

      def write_audits(appointment, before)
        name = current_user.name
        if appointment.status != before[:status]
          AuditLogger.record!(
            studio: current_studio, user: current_user, action: "appointment.status", subject: appointment,
            summary: "#{name} mudou o status de #{status_pt(before[:status])} para #{status_pt(appointment.status)}"
          )
        end
        price_changed = appointment.price_cents != before[:price_cents] || appointment.price_confirmed != before[:price_confirmed]
        if price_changed
          summary = if appointment.price_cents.nil?
            "#{name} deixou o valor a confirmar"
          elsif appointment.price_confirmed
            "#{name} confirmou o valor de #{MoneyFormat.brl(appointment.price_cents)}"
          else
            "#{name} alterou o valor para #{MoneyFormat.brl(appointment.price_cents)}"
          end
          AuditLogger.record!(
            studio: current_studio, user: current_user, action: "appointment.price", subject: appointment,
            summary: summary, metadata: { from: before[:price_cents], to: appointment.price_cents, confirmed: appointment.price_confirmed }
          )
        end
        return if appointment.starts_at == before[:starts_at]

        AuditLogger.record!(
          studio: current_studio, user: current_user, action: "appointment.time", subject: appointment,
          summary: "#{name} mudou o horário para #{AuditLogger.when(appointment.starts_at, current_studio)}"
        )
      end

      def status_pt(status)
        { "pending" => "Pendente", "confirmed" => "Confirmado", "completed" => "Concluído", "cancelled" => "Cancelado", "no_show" => "Não compareceu" }[status] || status
      end

      def overlap_json(appointment)
        {
          id: appointment.id,
          customer_name: appointment.customer_name,
          starts_at: appointment.starts_at,
          ends_at: appointment.ends_at,
          service: appointment.service.name
        }
      end

      def appointment_json(appointment, detail: false)
        paid = appointment.payments.loaded? ? appointment.payments.sum(&:amount_cents) : appointment.payments.sum(:amount_cents)
        json = appointment.as_json(only: %i[id starts_at ends_at status source customer_name customer_email customer_phone notes cancel_token price_cents price_confirmed]).merge(
          artist: { id: appointment.artist_id, name: appointment.artist.name },
          service: { id: appointment.service_id, name: appointment.service.name, duration_minutes: appointment.service.duration_minutes, price_from_cents: appointment.service.price_from_cents },
          paid_cents: paid
        )
        return json unless detail

        json.merge(
          payments: appointment.payments.sort_by(&:paid_at).map { |payment| payment_json(payment) },
          audits: AuditEvent.where(subject_type: "Appointment", subject_id: appointment.id).order(created_at: :desc).limit(20).map { |event| audit_json(event) }
        )
      end

      def payment_json(payment)
        {
          id: payment.id,
          amount_cents: payment.amount_cents,
          method: payment.method,
          note: payment.note,
          paid_at: payment.paid_at,
          recorded_by: payment.user&.name
        }
      end

      def audit_json(event)
        { id: event.id, summary: event.summary, created_at: event.created_at, actor: event.user&.name }
      end
    end
  end
end