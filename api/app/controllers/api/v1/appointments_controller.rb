module Api
  module V1
    class AppointmentsController < ApplicationController
      include VisibleAppointments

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
        artist = current_studio.users.artists.find(payload[:artist_id])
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

        apply_fee(appointment, before, payload)

        if needs_overlap_check?(appointment, before) && !ActiveModel::Type::Boolean.new.cast(params[:confirm_overlap])
          conflicts = Appointment.conflicts_for(
            studio: current_studio, artist_id: appointment.artist_id,
            starts_at: appointment.starts_at, ends_at: appointment.ends_at, except_id: appointment.id
          ).includes(:service)
          if conflicts.any?
            return render json: { error: "Esse horário já tem sessão.", overlaps: conflicts.map { |item| overlap_json(item) } }, status: :conflict
          end
        end

        Appointment.transaction do
          appointment.save!
          drop_automatic_payments(appointment, before)
        end
        appointment.payments.reset
        write_audits(appointment, before)
        notify_customer(appointment, before)
        render json: { appointment: appointment_json(appointment, detail: true) }
      end

      private

      # Multa: falta gera sozinha (se o estúdio ligou a multa). Cancelamento só
      # quando o dono pede (fee_cents: "auto" ou um valor). fee_cents 0 perdoa.
      def apply_fee(appointment, before, payload)
        fee_status = Appointment::FEE_STATUSES.include?(appointment.status)
        before[:fee_cents] = appointment.fee_cents
        unless fee_status
          appointment.fee_cents = nil
          return
        end

        if payload.key?(:fee_cents)
          raw = payload[:fee_cents]
          appointment.fee_cents = raw.to_s == "auto" ? current_studio.no_show_fee_for(appointment.price_cents) : parse_cents(raw).to_i
          if raw.to_s == "auto" && appointment.fee_cents.nil?
            appointment.errors.add(:base, "Ligue a multa por falta nas Configurações e defina o valor da sessão.")
            raise ActiveRecord::RecordInvalid, appointment
          end
        elsif appointment.status == "no_show" && before[:status] != "no_show"
          appointment.fee_cents = current_studio.no_show_fee_for(appointment.price_cents)
        elsif appointment.status != before[:status]
          appointment.fee_cents = nil
        end
      end

      # O valor que a baixa automática lançou sai do caixa se virou falta ou cancelamento.
      def drop_automatic_payments(appointment, before)
        return unless before[:status] == "completed" && appointment.status != "completed"

        appointment.payments.where(automatic: true, reviewed_at: nil).destroy_all
      end

      # Quem marcou precisa saber quando o estúdio cancela ou muda o horário.
      def notify_customer(appointment, before)
        return unless MailSettings.configured? && appointment.customer_email.present?

        if appointment.fee_cents.to_i.positive? && appointment.fee_cents.to_i != before[:fee_cents].to_i
          BookingMailer.fee_charged(appointment).deliver_later
          return
        end
        return if appointment.starts_at <= Time.current

        was_active = %w[pending confirmed].include?(before[:status])
        if was_active && appointment.status == "cancelled"
          BookingMailer.cancelled_by_studio(appointment).deliver_later
        elsif was_active && appointment.status.in?(%w[pending confirmed]) && appointment.starts_at != before[:starts_at]
          BookingMailer.rescheduled(appointment).deliver_later
        end
      end

      # Só confere choque quando a sessão passa a ocupar a agenda num horário
      # novo: mudou o horário ou voltou de cancelada/faltou para confirmada.
      def needs_overlap_check?(appointment, before)
        occupying = %w[pending confirmed]
        return false unless occupying.include?(appointment.status)

        appointment.starts_at != before[:starts_at] || !occupying.include?(before[:status])
      end

      def filtered_appointments
        scope = visible_appointments
        if STATUSES.include?(params[:status])
          scope = scope.where(status: params[:status])
        elsif period == "upcoming"
          # Em "Hoje em diante", cancelada e falta não aparecem (não ocupam a
          # agenda); o filtro de status continua mostrando. As já concluídas de
          # hoje ficam, para o dia aparecer inteiro.
          scope = scope.where.not(status: %w[cancelled no_show])
        end
        scope = scope.where(artist_id: params[:artist_id]) if current_user.manager? && params[:artist_id].present?
        scope = case period
        when "past" then scope.where(starts_at: ...Time.current)
        when "all" then scope
        else scope.where(starts_at: start_of_today..)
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

      def start_of_today
        (ActiveSupport::TimeZone[current_studio.timezone] || Time.zone).now.beginning_of_day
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
        if appointment.fee_cents.to_i != before[:fee_cents].to_i
          summary = appointment.fee_cents.to_i.positive? ?
            "Multa de #{MoneyFormat.brl(appointment.fee_cents)} para o cliente" :
            "#{name} perdoou a multa"
          AuditLogger.record!(studio: current_studio, user: current_user, action: "appointment.fee", subject: appointment,
            summary: summary, metadata: { from: before[:fee_cents], to: appointment.fee_cents })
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
        AppointmentSerializer.call(appointment, detail: detail)
      end
    end
  end
end
