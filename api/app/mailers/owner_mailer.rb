# E-mails para o dono da conta sobre o plano.
class OwnerMailer < ApplicationMailer
  COPY = {
    "trial_3d" => {
      subject: "Seu teste grátis acaba em poucos dias",
      lines: [ "Seu teste grátis vai até %{date}.", "Escolha um plano antes disso para o link de agendamento continuar no ar e os clientes seguirem marcando." ]
    },
    "trial_1d" => {
      subject: "Seu teste grátis acaba amanhã",
      lines: [ "Seu teste grátis acaba em %{date}.", "Escolha um plano hoje para o link de agendamento não pausar." ]
    },
    "trial_ended" => {
      subject: "Seu teste acabou e o link de agendamento pausou",
      lines: [ "Seu teste grátis terminou em %{date} e o link de agendamento está pausado.", "Sua agenda, clientes e caixa continuam guardados. Escolha um plano e o link volta na hora." ]
    },
    "payment_failed" => {
      subject: "A cobrança do seu plano não passou",
      lines: [ "Não conseguimos cobrar o seu plano.", "O link de agendamento continua no ar até %{date}. Atualize a forma de pagamento até lá para nada parar." ]
    },
    "grace_ending" => {
      subject: "Seu link de agendamento pausa em breve",
      lines: [ "A cobrança do seu plano ainda está pendente.", "Se nada mudar, o link de agendamento pausa em %{date}. Leva um minuto para resolver." ]
    },
    "paused" => {
      subject: "Seu link de agendamento está pausado",
      lines: [ "O link de agendamento pausou em %{date} porque o plano não está em dia.", "Sua agenda, clientes e caixa continuam guardados. Assim que o plano voltar, os clientes voltam a marcar." ]
    },
    "cancel_ending" => {
      subject: "Seu plano termina em breve",
      lines: [ "Você cancelou o plano e o acesso vai até %{date}.", "Depois disso o link de agendamento pausa. Se mudou de ideia, é só reativar." ]
    }
  }.freeze

  def team_paused(owner, studio, names)
    @owner = owner
    @studio = studio
    plan_name = { "solo" => "Solo", "studio" => "Studio" }.fetch(studio.plan, studio.plan)
    allowance = studio.artist_limit == 1 ? "1 tatuador" : "#{studio.artist_limit} tatuadores"
    @lines = [
      "O plano #{plan_name} inclui #{allowance}, e a equipe tem #{studio.artists.count}.",
      "Por isso #{names.to_sentence(words_connector: ", ", two_words_connector: " e ", last_word_connector: " e ")} #{names.one? ? "saiu" : "saíram"} do link de agendamento. Os horários já marcados continuam na agenda.",
      "Para todo mundo voltar ao link, é só mudar de plano."
    ]
    @plans_url = "#{MailSettings.web_origin}/app/assinatura"
    mail(to: owner.email, subject: "Parte da equipe saiu do link de agendamento", template_name: "billing")
  end

  def auto_digest(owner, studio, appointments, day)
    @owner = owner
    @studio = studio
    zone = ActiveSupport::TimeZone[studio.timezone] || Time.zone
    @rows = appointments.map do |appointment|
      automatic = appointment.payments.select(&:automatic)
      {
        time: appointment.starts_at.in_time_zone(zone).strftime("%H:%M"),
        customer: appointment.customer_name,
        service: appointment.service.name,
        value: MoneyFormat.brl(automatic.sum(&:amount_cents)),
        method: automatic.any? ? automatic.map { |payment| Payment.label(payment.method) }.uniq.join(", ") : "Sem lançamento"
      }
    end
    @total = MoneyFormat.brl(appointments.sum { |appointment| appointment.payments.select(&:automatic).sum(&:amount_cents) })
    @cash_url = "#{MailSettings.web_origin}/app/relatorio"
    mail(to: owner.email, subject: "Confira as baixas automáticas de hoje (#{day.strftime("%d/%m")})")
  end

  def billing(owner, studio, kind, date)
    copy = COPY.fetch(kind)
    @owner = owner
    @studio = studio
    @lines = copy[:lines].map { |line| format(line, date: date.strftime("%d/%m/%Y")) }
    @plans_url = "#{MailSettings.web_origin}/app/assinatura"
    mail(to: owner.email, subject: copy[:subject])
  end
end
