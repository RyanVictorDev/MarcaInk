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

  def billing(owner, studio, kind, date)
    copy = COPY.fetch(kind)
    @owner = owner
    @studio = studio
    @lines = copy[:lines].map { |line| format(line, date: date.strftime("%d/%m/%Y")) }
    @plans_url = "#{MailSettings.web_origin}/app/assinatura"
    mail(to: owner.email, subject: copy[:subject])
  end
end
