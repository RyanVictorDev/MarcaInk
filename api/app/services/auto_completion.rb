# Baixa automática: horário confirmado que já terminou vira "Concluído" sozinho.
#
# O dono só mexe no que fugiu da regra (falta ou cancelamento). Se o estúdio
# escolheu uma forma de pagamento padrão, o valor do atendimento entra no caixa
# junto, marcado como automático; ao trocar para falta ou cancelado, esse
# lançamento sai.
#
# Roda com o painel aberto (antes de listar agenda, caixa e clientes) e também
# pelo bin/rails reminders:send, então funciona mesmo sem tarefa agendada.
class AutoCompletion
  # Folga depois do fim do horário, para o dono marcar falta antes da baixa.
  GRACE = 15.minutes

  def self.run(now: Time.current, studio: nil)
    new(now: now, studio: studio).run
  end

  def initialize(now:, studio:)
    @now = now
    @studio = studio
  end

  def due
    scope = Appointment.joins(:studio)
      .where(studios: { auto_complete: true })
      .where(status: %w[pending confirmed])
      .where.not(price_cents: nil)
      .where(ends_at: ...(@now - GRACE))
    scope = scope.where(studio_id: @studio.id) if @studio
    scope
  end

  # Devolve quantos atendimentos receberam baixa.
  def run
    done = 0
    due.includes(:studio, :payments).find_each do |appointment|
      Appointment.transaction do
        # Só dá baixa se ninguém mexeu no meio do caminho.
        changed = Appointment.where(id: appointment.id, status: %w[pending confirmed])
          .update_all(status: "completed", auto_completed_at: @now, updated_at: @now)
        next if changed.zero?

        record_payment(appointment)
        AuditLogger.record!(
          studio: appointment.studio, user: nil, action: "appointment.auto_completed", subject: appointment,
          summary: "Baixa automática: concluído depois do horário"
        )
        done += 1
      end
    end
    done
  end

  private

  def record_payment(appointment)
    method = appointment.studio.auto_payment_method
    return if method.blank?

    owed = appointment.price_cents.to_i - appointment.payments.sum(&:amount_cents)
    return unless owed.positive?

    appointment.payments.create!(
      studio: appointment.studio, amount_cents: owed, method: method,
      note: "Baixa automática", paid_at: appointment.starts_at, automatic: true
    )
  end
end
