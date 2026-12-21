# Avisa o dono por e-mail antes e depois de o plano parar, no estilo das sequências
# de cobrança das ferramentas de assinatura: aviso antes do fim do teste, aviso na
# hora em que a cobrança falha, lembrete antes de a tolerância acabar e aviso de
# link pausado. Cada aviso sai uma vez por ciclo (billing_notices guarda o que saiu).
#
# Roda junto com os lembretes (bin/rails billing:notify).
class BillingNotifier
  # Avisos de coisas que já pararam só saem até essa quantidade de dias depois.
  LATE_LIMIT_DAYS = 7

  def self.run(now: Time.current)
    return 0 unless MailSettings.configured?

    Studio.where(subscription_status: %w[trialing past_due cancelled]).find_each.sum do |studio|
      new(studio, now).call
    end
  end

  def initialize(studio, now)
    @studio = studio
    @now = now
    @zone = ActiveSupport::TimeZone[studio.timezone] || Time.zone
    @today = now.in_time_zone(@zone).to_date
  end

  # Devolve 1 se mandou um aviso, 0 se não havia nada a mandar.
  def call
    kind, key, deadline = due_notice
    return 0 unless kind
    return 0 if @studio.billing_notices.key?(key)

    owner = @studio.account_owner
    return 0 unless owner

    OwnerMailer.billing(owner, @studio, kind, deadline).deliver_now
    @studio.update_column(:billing_notices, @studio.billing_notices.merge(key => @now.iso8601))
    1
  rescue StandardError => error
    Rails.logger.error("Falha no aviso de cobrança da conta #{@studio.id}: #{error.class}: #{error.message}")
    0
  end

  def due_notice
    case @studio.subscription_status
    when "trialing" then trial_notice
    when "past_due" then past_due_notice
    when "cancelled" then cancelled_notice
    end
  end

  private

  def local_day(time)
    time.in_time_zone(@zone).to_date
  end

  def trial_notice
    return unless @studio.trial_ends_at

    end_day = local_day(@studio.trial_ends_at)
    days = (end_day - @today).to_i
    tag = end_day.iso8601
    if @now >= @studio.trial_ends_at
      [ "trial_ended", "trial_ended:#{tag}", end_day ] if -days <= LATE_LIMIT_DAYS
    elsif days <= 1
      [ "trial_1d", "trial_1d:#{tag}", end_day ]
    elsif days <= 3
      [ "trial_3d", "trial_3d:#{tag}", end_day ]
    end
  end

  def past_due_notice
    return unless @studio.past_due_since

    deadline = @studio.past_due_deadline
    tag = local_day(@studio.past_due_since).iso8601
    if @now >= deadline
      [ "paused", "paused:#{tag}", local_day(deadline) ] if (@now - deadline) <= LATE_LIMIT_DAYS.days
    elsif deadline - @now <= 2.days
      [ "grace_ending", "grace_ending:#{tag}", local_day(deadline) ]
    else
      [ "payment_failed", "payment_failed:#{tag}", local_day(deadline) ]
    end
  end

  def cancelled_notice
    return unless @studio.current_period_end

    end_day = @studio.current_period_end
    days = (end_day - @today).to_i
    tag = end_day.iso8601
    if days.negative?
      [ "paused", "paused:cancelled:#{tag}", end_day ] if -days <= LATE_LIMIT_DAYS
    elsif days <= 3
      [ "cancel_ending", "cancel_ending:#{tag}", end_day ]
    end
  end
end
