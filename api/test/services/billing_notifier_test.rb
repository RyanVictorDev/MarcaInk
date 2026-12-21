require "test_helper"

class BillingNotifierTest < ActiveSupport::TestCase
  setup do
    ActionMailer::Base.deliveries.clear
    @saved_smtp = ENV["SMTP_ADDRESS"]
    ENV["SMTP_ADDRESS"] = "smtp.teste.com"
    @now = Time.zone.local(2027, 3, 10, 12, 0)
  end

  teardown { @saved_smtp ? ENV["SMTP_ADDRESS"] = @saved_smtp : ENV.delete("SMTP_ADDRESS") }

  def studio_with_owner(**attrs)
    studio = create_studio(**attrs)
    @owner = create_user(studio, role: "owner", email: "dono@teste.com")
    studio
  end

  def subjects
    ActionMailer::Base.deliveries.map(&:subject)
  end

  test "avisa 3 dias e 1 dia antes do fim do teste, e quando acaba, uma vez cada" do
    studio_with_owner(subscription_status: "trialing", trial_ends_at: @now + 3.days)
    assert_equal 1, BillingNotifier.run(now: @now)
    assert_equal 0, BillingNotifier.run(now: @now + 1.hour)
    BillingNotifier.run(now: @now + 2.days + 1.hour)
    BillingNotifier.run(now: @now + 3.days + 1.hour)

    assert_equal [ "Seu teste grátis acaba em poucos dias", "Seu teste grátis acaba amanhã", "Seu teste acabou e o link de agendamento pausou" ], subjects
    assert_equal [ "dono@teste.com" ], ActionMailer::Base.deliveries.first.to
  end

  test "cobrança que falhou: aviso na hora, lembrete antes da tolerância acabar e link pausado" do
    studio = studio_with_owner(subscription_status: "past_due", past_due_since: @now)
    travel_to(@now) { assert studio.subscription_active? }

    BillingNotifier.run(now: @now + 1.hour)
    BillingNotifier.run(now: @now + 5.days + 1.hour)
    BillingNotifier.run(now: @now + 7.days + 1.hour)

    assert_equal [ "A cobrança do seu plano não passou", "Seu link de agendamento pausa em breve", "Seu link de agendamento está pausado" ], subjects
    assert_match "17/03/2027", ActionMailer::Base.deliveries.first.text_part.body.to_s
    travel_to(@now + 7.days + 1.hour) { refute studio.subscription_active? }
  end

  test "plano cancelado avisa antes de terminar" do
    studio_with_owner(subscription_status: "cancelled", current_period_end: (@now + 2.days).to_date)
    BillingNotifier.run(now: @now)
    assert_equal [ "Seu plano termina em breve" ], subjects
  end

  test "não manda nada sem SMTP nem para plano em dia" do
    studio_with_owner(subscription_status: "active", current_period_end: (@now + 20.days).to_date)
    assert_equal 0, BillingNotifier.run(now: @now)
    ENV.delete("SMTP_ADDRESS")
    studio_with_owner(slug: "outra", subscription_status: "trialing", trial_ends_at: @now + 1.day)
    assert_equal 0, BillingNotifier.run(now: @now)
  end

  test "falha de cobrança abre a tolerância uma vez e a renovação fecha" do
    studio = studio_with_owner(subscription_status: "active", abacate_subscription_id: "sub_1")
    data = { "subscription" => { "id" => "sub_1" } }
    travel_to(@now) { AbacatePay::SubscriptionEvent.new("subscription.payment_failed", data).call }
    travel_to(@now + 2.days) { AbacatePay::SubscriptionEvent.new("subscription.payment_failed", data).call }
    assert_equal @now, studio.reload.past_due_since

    AbacatePay::SubscriptionEvent.new("subscription.renewed", data).call
    assert_equal "active", studio.reload.subscription_status
    assert_nil studio.past_due_since
  end

  test "avisa uma vez quando parte da equipe sai do link por causa do plano" do
    studio = studio_with_owner(subscription_status: "trialing", trial_ends_at: @now + 30.days, plan: "solo")
    @owner.update_columns(created_at: @now - 3.days)
    create_user(studio, name: "Duda Traço")
    studio.update!(subscription_status: "active", current_period_end: (@now + 20.days).to_date)

    assert_equal 1, BillingNotifier.run(now: @now)
    assert_equal 0, BillingNotifier.run(now: @now + 1.hour)
    mail = ActionMailer::Base.deliveries.last
    assert_equal "Parte da equipe saiu do link de agendamento", mail.subject
    assert_match "Duda Traço saiu do link", mail.text_part.body.to_s
  end
end
