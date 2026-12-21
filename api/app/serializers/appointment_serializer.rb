# JSON de uma sessão para o painel. Usado pela agenda e pelos pagamentos.
class AppointmentSerializer
  FIELDS = %i[id starts_at ends_at status source customer_name customer_email customer_phone notes cancel_token price_cents price_confirmed reminder_sent_at tattoo_placement tattoo_size auto_completed_at fee_cents].freeze

  def self.call(appointment, detail: false)
    new(appointment).as_json(detail: detail)
  end

  def initialize(appointment)
    @appointment = appointment
  end

  def as_json(detail: false)
    json = @appointment.as_json(only: FIELDS).merge(
      artist: { id: @appointment.artist_id, name: @appointment.artist.name },
      service: {
        id: @appointment.service_id,
        name: @appointment.service.name,
        duration_minutes: @appointment.service.duration_minutes,
        price_from_cents: @appointment.service.price_from_cents
      },
      paid_cents: paid_cents,
      open_fee_cents: @appointment.open_fee_cents
    )
    return json unless detail

    json.merge(payments: payments_json, audits: audits_json)
  end

  private

  def paid_cents
    payments = @appointment.payments
    payments.loaded? ? payments.sum(&:amount_cents) : payments.sum(:amount_cents)
  end

  def payments_json
    @appointment.payments.includes(:user).sort_by(&:paid_at).map do |payment|
      {
        id: payment.id,
        amount_cents: payment.amount_cents,
        method: payment.method,
        note: payment.note,
        automatic: payment.automatic,
        paid_at: payment.paid_at,
        recorded_by: payment.user&.name
      }
    end
  end

  def audits_json
    AuditEvent.where(subject_type: "Appointment", subject_id: @appointment.id)
      .includes(:user).order(created_at: :desc).limit(20)
      .map { |event| { id: event.id, summary: event.summary, created_at: event.created_at, actor: event.user&.name } }
  end
end
