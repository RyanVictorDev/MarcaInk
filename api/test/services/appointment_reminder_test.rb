require "test_helper"

class AppointmentReminderTest < ActiveSupport::TestCase
  # Faz o papel da API do WhatsApp sem sair para a internet.
  class FakeWhatsapp
    attr_reader :sent

    def initialize(ok: true)
      @ok = ok
      @sent = []
    end

    def send_template(**message)
      @sent << message
      @ok
    end
  end

  setup do
    ActionMailer::Base.deliveries.clear
    @studio = create_studio
    @artist = create_user(@studio)
    @service = create_service(@studio)
    @now = Time.zone.local(2027, 3, 10, 9, 0)
    @saved_env = ENV.to_h.slice("SMTP_ADDRESS", "WHATSAPP_TOKEN", "WHATSAPP_PHONE_NUMBER_ID")
    ENV["SMTP_ADDRESS"] = "smtp.teste.com"
    ENV.delete("WHATSAPP_TOKEN")
    ENV.delete("WHATSAPP_PHONE_NUMBER_ID")
  end

  teardown do
    %w[SMTP_ADDRESS WHATSAPP_TOKEN WHATSAPP_PHONE_NUMBER_ID].each { |key| ENV.delete(key) }
    @saved_env.each { |key, value| ENV[key] = value }
  end

  def book(starts_at:, created_at: @now - 2.days, status: "confirmed", email: "cliente@teste.com")
    appointment = @studio.appointments.create!(
      artist: @artist, service: @service, starts_at: starts_at, status: status, source: "manual",
      customer_name: "Lucas Andrade", customer_email: email, customer_phone: "85999998888"
    )
    appointment.update_columns(created_at: created_at)
    appointment
  end

  test "manda e-mail só para quem tem horário nas próximas 24 horas" do
    tomorrow = book(starts_at: @now + 20.hours)
    far = book(starts_at: @now + 3.days)
    past = book(starts_at: @now - 1.hour)
    cancelled = book(starts_at: @now + 10.hours, status: "cancelled")

    assert_equal 1, AppointmentReminder.run(now: @now, whatsapp: FakeWhatsapp.new)

    assert_equal [ "cliente@teste.com" ], ActionMailer::Base.deliveries.flat_map(&:to)
    assert_match "é amanhã", ActionMailer::Base.deliveries.first.subject
    assert_equal @now, tomorrow.reload.reminder_sent_at
    [ far, past, cancelled ].each { |appointment| assert_nil appointment.reload.reminder_sent_at }
  end

  test "perto demais do horário, o lembrete pede para avisar em vez de mandar o link de cancelar" do
    @studio.update!(cancellation_hours: 24, phone: "85988887777")
    book(starts_at: @now + 5.hours)
    AppointmentReminder.run(now: @now, whatsapp: FakeWhatsapp.new)

    mail = ActionMailer::Base.deliveries.last
    assert_match "é hoje", mail.subject
    assert_match "avise pelo WhatsApp (85) 98888-7777", mail.text_part.body.to_s
    refute_match "/cancelar/", mail.text_part.body.to_s
  end

  test "não lembra duas vezes" do
    book(starts_at: @now + 5.hours)

    assert_equal 1, AppointmentReminder.run(now: @now, whatsapp: FakeWhatsapp.new)
    assert_equal 0, AppointmentReminder.run(now: @now + 15.minutes, whatsapp: FakeWhatsapp.new)
    assert_equal 1, ActionMailer::Base.deliveries.size
  end

  test "não lembra quem marcou em cima da hora" do
    book(starts_at: @now + 2.hours, created_at: @now - 30.minutes)

    assert_equal 0, AppointmentReminder.run(now: @now, whatsapp: FakeWhatsapp.new)
  end

  test "não lembra quando a assinatura do estúdio acabou" do
    @studio.update_columns(subscription_status: "past_due")
    book(starts_at: @now + 5.hours)

    assert_equal 0, AppointmentReminder.run(now: @now, whatsapp: FakeWhatsapp.new)
  end

  test "manda pelo WhatsApp com os dados do horário quando a API está configurada" do
    ENV.delete("SMTP_ADDRESS")
    ENV["WHATSAPP_TOKEN"] = "token"
    ENV["WHATSAPP_PHONE_NUMBER_ID"] = "123"
    appointment = book(starts_at: @now + 6.hours, email: nil)
    whatsapp = FakeWhatsapp.new

    assert_equal 1, AppointmentReminder.run(now: @now, whatsapp: whatsapp)

    message = whatsapp.sent.first
    assert_equal "85999998888", message[:to]
    assert_equal "lembrete_agendamento", message[:template]
    local = appointment.starts_at.in_time_zone(@studio.timezone)
    assert_equal [ "Lucas", @studio.name, @service.name, local.strftime("%d/%m"), local.strftime("%H:%M") ], message[:params]
  end

  test "se nada saiu, tenta de novo na próxima rodada" do
    ENV.delete("SMTP_ADDRESS")
    ENV["WHATSAPP_TOKEN"] = "token"
    ENV["WHATSAPP_PHONE_NUMBER_ID"] = "123"
    appointment = book(starts_at: @now + 6.hours)

    assert_equal 0, AppointmentReminder.run(now: @now, whatsapp: FakeWhatsapp.new(ok: false))
    assert_nil appointment.reload.reminder_sent_at
    assert_equal 1, AppointmentReminder.run(now: @now + 15.minutes, whatsapp: FakeWhatsapp.new)
  end

  test "sem e-mail nem WhatsApp configurados, não marca nada" do
    ENV.delete("SMTP_ADDRESS")
    appointment = book(starts_at: @now + 5.hours)

    assert_equal 0, AppointmentReminder.run(now: @now, whatsapp: FakeWhatsapp.new)
    assert_nil appointment.reload.reminder_sent_at
  end

  test "número brasileiro ganha o 55 do país" do
    assert_equal "5585999998888", WhatsappCloud.international("(85) 99999-8888")
    assert_equal "5585999998888", WhatsappCloud.international("5585999998888")
  end
end
