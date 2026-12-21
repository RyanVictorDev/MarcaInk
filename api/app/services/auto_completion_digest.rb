# E-mail do fim do dia para o dono conferir as baixas automáticas.
#
# Roda junto com o bin/rails reminders:send (a cada 15 minutos). A partir das
# 21h no fuso do estúdio, quem tem a baixa automática ligada recebe uma vez por
# dia a lista do que foi concluído sozinho, com o valor e a forma lançados.
class AutoCompletionDigest
  HOUR = 21

  def self.run(now: Time.current)
    new(now: now).run
  end

  def initialize(now:)
    @now = now
  end

  # Devolve quantos e-mails saíram.
  def run
    return 0 unless MailSettings.configured?

    sent = 0
    Studio.where(auto_complete: true).find_each do |studio|
      sent += 1 if deliver(studio)
    end
    sent
  end

  def rows_for(studio, day)
    zone = zone_for(studio)
    start = zone.local(day.year, day.month, day.day)
    studio.appointments.where(starts_at: start...(start + 1.day)).where.not(auto_completed_at: nil)
      .where(status: "completed").includes(:service, :artist, :payments).order(:starts_at).to_a
      .reject { |appointment| (automatic = appointment.payments.select(&:automatic)).any? && automatic.all?(&:reviewed_at) }
  end

  private

  def deliver(studio)
    local = @now.in_time_zone(zone_for(studio))
    day = local.to_date
    return false if local.hour < HOUR || studio.auto_digest_sent_on == day
    # Marca antes de mandar: duas execuções ao mesmo tempo não mandam em dobro.
    claimed = Studio.where(id: studio.id).where("auto_digest_sent_on IS NULL OR auto_digest_sent_on < ?", day)
      .update_all(auto_digest_sent_on: day)
    return false if claimed.zero?

    AutoCompletion.run(now: @now, studio: studio)
    rows = rows_for(studio, day)
    owner = studio.account_owner
    return false if rows.empty? || owner.nil?

    OwnerMailer.auto_digest(owner, studio, rows, day).deliver_now
    true
  end

  def zone_for(studio)
    ActiveSupport::TimeZone[studio.timezone] || Time.zone
  end
end
