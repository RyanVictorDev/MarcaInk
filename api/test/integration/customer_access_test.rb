require "test_helper"

class CustomerAccessTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @studio = create_studio
    @owner = create_user(@studio, role: "owner")
    @service = create_service(@studio)
    @day = next_open_day(@studio)
    ENV["SMTP_ADDRESS"] = "smtp.teste.com"
    ActionMailer::Base.deliveries.clear
    @mine = appointment_at(14, customer_email: "lucas@email.com")
    @other = appointment_at(16, customer_name: "Outra Pessoa", customer_phone: "11912345678", customer_email: "outra@email.com")
  end

  teardown { ENV.delete("SMTP_ADDRESS") }

  def appointment_at(hour, **attrs)
    @studio.appointments.create!({
      artist: @owner, service: @service, source: "manual", status: "confirmed",
      customer_name: "Lucas Martins", customer_phone: "11987654321",
      starts_at: local_time(@studio, @day, hour)
    }.merge(attrs))
  end

  def request_code(contact)
    perform_enqueued_jobs do
      post "/api/v1/public/studios/#{@studio.slug}/access", params: { contact: contact }, as: :json
    end
  end

  def last_code
    ActionMailer::Base.deliveries.last.text_part.body.to_s[/\b\d{6}\b/]
  end

  test "pelo WhatsApp, o código vai para o e-mail do agendamento e mostra só os horários dele" do
    request_code("(11) 98765-4321")
    assert_response :ok
    assert_equal [ "lucas@email.com" ], ActionMailer::Base.deliveries.last.to

    post "/api/v1/public/studios/#{@studio.slug}/access/verify", params: { contact: "11987654321", code: last_code }, as: :json
    assert_response :ok
    token = json["token"]

    get "/api/v1/public/studios/#{@studio.slug}/my-appointments", headers: { "X-Customer-Token" => token }
    assert_response :ok
    assert_equal "Lucas Martins", json["name"]
    assert_equal [ @mine.cancel_token ], json["upcoming"].map { |row| row["cancel_token"] }
    assert json["upcoming"].first["cancellable"]
  end

  test "contato sem horário recebe a mesma resposta e nenhum e-mail" do
    request_code("ninguem@email.com")
    assert_response :ok
    assert_empty ActionMailer::Base.deliveries
  end

  test "código errado conta tentativa e trava depois do limite" do
    request_code("lucas@email.com")
    code = last_code
    5.times { post "/api/v1/public/studios/#{@studio.slug}/access/verify", params: { contact: "lucas@email.com", code: "000000" }, as: :json }
    post "/api/v1/public/studios/#{@studio.slug}/access/verify", params: { contact: "lucas@email.com", code: code }, as: :json
    assert_response :unprocessable_entity
  end

  test "token de outro estúdio ou sem token não abre nada" do
    get "/api/v1/public/studios/#{@studio.slug}/my-appointments"
    assert_response :unauthorized

    other = create_studio(slug: "outro-estudio")
    token = Rails.application.message_verifier(:customer_access).generate({ "studio_id" => other.id, "email" => "lucas@email.com" }, purpose: :customer_access)
    get "/api/v1/public/studios/#{@studio.slug}/my-appointments", headers: { "X-Customer-Token" => token }
    assert_response :unauthorized
  end

  test "código usado não vale de novo" do
    request_code("lucas@email.com")
    code = last_code
    post "/api/v1/public/studios/#{@studio.slug}/access/verify", params: { contact: "lucas@email.com", code: code }, as: :json
    assert_response :ok
    post "/api/v1/public/studios/#{@studio.slug}/access/verify", params: { contact: "lucas@email.com", code: code }, as: :json
    assert_response :unprocessable_entity
  end
end
