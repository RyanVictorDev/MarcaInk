require "test_helper"

# Situações do dia a dia que pegam o cliente de surpresa se o sistema não avisar.
class RealLifeTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    ActionMailer::Base.deliveries.clear
    @saved_smtp = ENV["SMTP_ADDRESS"]
    ENV["SMTP_ADDRESS"] = "smtp.teste.com"
    @studio = create_studio
    @owner = create_user(@studio, role: "owner")
    @artist = create_user(@studio, name: "Duda Traço")
    @service = create_service(@studio)
    @day = next_open_day(@studio)
  end

  teardown { @saved_smtp ? ENV["SMTP_ADDRESS"] = @saved_smtp : ENV.delete("SMTP_ADDRESS") }

  def booking(hour, email: "cliente@teste.com")
    @studio.appointments.create!(
      artist: @artist, service: @service, source: "public", customer_name: "Lucas Andrade",
      customer_phone: "85991230001", customer_email: email, starts_at: local_time(@studio, @day, hour)
    )
  end

  test "fechar um dia mostra quem já estava marcado para avisar" do
    booking(10)
    post "/api/v1/closed_days", headers: auth_headers(@owner), as: :json, params: { closed_day: { day: @day.iso8601 } }
    assert_response :created
    assert_equal [ "Lucas Andrade" ], json["affected"].map { |item| item["customer_name"] }
  end

  test "fechar só a tarde não lista quem vem de manhã" do
    booking(10)
    post "/api/v1/closed_days", headers: auth_headers(@owner), as: :json,
      params: { closed_day: { day: @day.iso8601, starts_at: "13:00", ends_at: "18:00" } }
    assert_response :created
    assert_empty json["affected"]
  end

  test "não tira da equipe quem ainda tem cliente marcado" do
    booking(10)
    delete "/api/v1/artists/#{@artist.id}", headers: auth_headers(@owner)
    assert_response :unprocessable_entity
    assert_match "1 horário marcado", json["error"]
    assert @artist.reload.active?
  end

  test "cliente recebe e-mail quando o estúdio cancela" do
    appointment = booking(10)
    perform_enqueued_jobs do
      patch "/api/v1/appointments/#{appointment.id}", headers: auth_headers(@owner), as: :json, params: { appointment: { status: "cancelled" } }
    end
    assert_response :success
    mail = ActionMailer::Base.deliveries.last
    assert_match "foi cancelada", mail.subject
    assert_match "/s/#{@studio.slug}", mail.text_part.body.to_s
  end

  test "cliente recebe e-mail quando o horário muda" do
    appointment = booking(10)
    perform_enqueued_jobs do
      patch "/api/v1/appointments/#{appointment.id}", headers: auth_headers(@owner), as: :json,
        params: { appointment: { starts_at: local_time(@studio, @day, 15).iso8601 } }
    end
    assert_response :success
    assert_match "mudou de horário", ActionMailer::Base.deliveries.last.subject
  end

  test "concluir uma sessão não manda e-mail" do
    appointment = booking(10)
    appointment.update_columns(price_cents: 40_00)
    perform_enqueued_jobs do
      patch "/api/v1/appointments/#{appointment.id}", headers: auth_headers(@owner), as: :json, params: { appointment: { status: "completed" } }
    end
    assert_empty ActionMailer::Base.deliveries
  end
end
