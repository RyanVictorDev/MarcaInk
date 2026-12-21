require "test_helper"

class AutoCompletionAndFeeTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio
    @owner = create_user(@studio, role: "owner")
    @service = create_service(@studio)
    @day = next_open_day(@studio)
  end

  def appointment_at(hour, day: @day, **attrs)
    @studio.appointments.create!({
      artist: @owner, service: @service, source: "manual", status: "confirmed",
      customer_name: "Lucas Martins", customer_phone: "11987654321",
      starts_at: local_time(@studio, day, hour)
    }.merge(attrs))
  end

  def book_public
    post "/api/v1/public/studios/#{@studio.slug}/book", as: :json, params: {
      booking: {
        artist_id: @owner.id, service_id: @service.id, starts_at: local_time(@studio, @day + 7, 14).iso8601,
        customer_name: "Lucas Martins", customer_email: "lucas@email.com", customer_phone: "(11) 98765-4321"
      }
    }
  end

  test "baixa automática conclui o que já passou e lança no caixa com a forma padrão" do
    @studio.update!(auto_complete: true, auto_payment_method: "pix")
    done = appointment_at(10)
    later = appointment_at(16)

    travel_to local_time(@studio, @day, 12) do
      assert_equal 1, AutoCompletion.run
    end
    assert_equal "completed", done.reload.status
    assert done.auto_completed_at.present?
    assert_equal [ [ 300_00, "pix", true ] ], done.payments.map { |p| [ p.amount_cents, p.method, p.automatic ] }
    assert_equal "confirmed", later.reload.status
  end

  test "vem desligada; sem forma padrão, só marca como concluído" do
    untouched = appointment_at(10, day: @day - 1)
    travel_to(local_time(@studio, @day - 1, 18)) { AutoCompletion.run }
    assert_equal "confirmed", untouched.reload.status

    @studio.update!(auto_complete: true)
    first = appointment_at(10)
    travel_to(local_time(@studio, @day, 12)) { AutoCompletion.run }
    assert_equal "completed", first.reload.status
    assert_empty first.payments

    @studio.update!(auto_complete: false)
    second = appointment_at(11, day: @day + 1)
    travel_to(local_time(@studio, @day + 1, 18)) { AutoCompletion.run }
    assert_equal "confirmed", second.reload.status
  end

  test "a agenda já mostra a baixa sem tarefa agendada" do
    @studio.update!(auto_complete: true)
    appointment = appointment_at(10)
    travel_to local_time(@studio, @day, 12) do
      get "/api/v1/appointments", headers: auth_headers(@owner), params: { period: "all" }
    end
    assert_equal "completed", json["appointments"].first["status"]
    assert_equal "completed", appointment.reload.status
  end

  test "trocar a baixa automática para falta tira o valor do caixa e cobra a multa" do
    @studio.update!(auto_complete: true, auto_payment_method: "pix", no_show_fee_percent: 20)
    appointment = appointment_at(10)
    travel_to(local_time(@studio, @day, 12)) { AutoCompletion.run }
    assert_equal 1, appointment.payments.count

    travel_to local_time(@studio, @day, 13) do
      patch "/api/v1/appointments/#{appointment.id}", headers: auth_headers(@owner), as: :json, params: { appointment: { status: "no_show" } }
    end
    assert_response :ok
    assert_equal 60_00, json.dig("appointment", "fee_cents")
    assert_equal 60_00, json.dig("appointment", "open_fee_cents")
    assert_equal 0, appointment.payments.count
  end

  test "multa em aberto barra o agendamento pelo link até ser paga" do
    @studio.update!(no_show_fee_percent: 20, pix_key: "pix@estudio.com")
    missed = appointment_at(10, status: "no_show", fee_cents: 60_00)

    book_public
    assert_response :payment_required
    assert_equal 60_00, json.dig("fee", "amount_cents")
    assert_equal "pix@estudio.com", json.dig("fee", "pix_key")

    post "/api/v1/appointments/#{missed.id}/payments", headers: auth_headers(@owner), as: :json,
      params: { payment: { amount_cents: 60_00, method: "pix" } }
    assert_response :created
    assert_equal 0, json.dig("appointment", "open_fee_cents")

    book_public
    assert_response :created
  end

  test "perdoar a multa libera o cliente; cancelamento só tem multa se o dono cobrar" do
    @studio.update!(no_show_fee_percent: 20)
    cancelled = appointment_at(10)
    patch "/api/v1/appointments/#{cancelled.id}", headers: auth_headers(@owner), as: :json, params: { appointment: { status: "cancelled" } }
    assert_nil json.dig("appointment", "fee_cents")

    patch "/api/v1/appointments/#{cancelled.id}", headers: auth_headers(@owner), as: :json, params: { appointment: { fee_cents: "auto" } }
    assert_equal 60_00, json.dig("appointment", "open_fee_cents")
    get "/api/v1/clients", headers: auth_headers(@owner)

    patch "/api/v1/appointments/#{cancelled.id}", headers: auth_headers(@owner), as: :json, params: { appointment: { fee_cents: 0 } }
    assert_equal 0, json.dig("appointment", "open_fee_cents")
    book_public
    assert_response :created
  end

  test "multa desligada: falta não gera cobrança" do
    appointment = appointment_at(10)
    patch "/api/v1/appointments/#{appointment.id}", headers: auth_headers(@owner), as: :json, params: { appointment: { status: "no_show" } }
    assert_nil json.dig("appointment", "fee_cents")
    book_public
    assert_response :created
  end

  test "clientes mostra quem está devendo" do
    appointment_at(10, status: "no_show", fee_cents: 45_00)
    get "/api/v1/clients", headers: auth_headers(@owner)
    assert_equal 45_00, json["clients"].first["open_fee_cents"]
  end

  test "e-mail da multa traz o valor e a chave Pix" do
    @studio.update!(pix_key: "pix@estudio.com", phone: "85988887777")
    appointment = appointment_at(10, status: "no_show", fee_cents: 60_00, customer_email: "lucas@email.com")
    mail = BookingMailer.fee_charged(appointment)
    body = mail.text_part.body.to_s
    assert_match "R$ 60,00", body
    assert_match "pix@estudio.com", body
    assert_match "(85) 98888-7777", body
    assert_equal "Multa por falta · Estúdio Teste", mail.subject
  end

  test "multa também pega quem volta com outro WhatsApp e o mesmo e-mail" do
    appointment_at(10, status: "no_show", fee_cents: 60_00, customer_email: "lucas@email.com")
    post "/api/v1/public/studios/#{@studio.slug}/book", as: :json, params: {
      booking: {
        artist_id: @owner.id, service_id: @service.id, starts_at: local_time(@studio, @day + 7, 14).iso8601,
        customer_name: "Lucas Martins", customer_email: "Lucas@Email.com", customer_phone: "(11) 91234-5678"
      }
    }
    assert_response :payment_required
  end

  test "e-mail do fim do dia lista as baixas e o caixa marca como conferido" do
    @studio.update!(auto_complete: true, auto_payment_method: "pix")
    appointment_at(10)
    appointment_at(14)
    ActionMailer::Base.deliveries.clear
    ENV["SMTP_ADDRESS"] = "smtp.teste.com"

    travel_to(local_time(@studio, @day, 20)) { assert_equal 0, AutoCompletionDigest.run }
    travel_to(local_time(@studio, @day, 21, 5)) { assert_equal 1, AutoCompletionDigest.run }
    travel_to(local_time(@studio, @day, 22)) { assert_equal 0, AutoCompletionDigest.run }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @owner.email ], mail.to
    assert_match "2 sessões", mail.text_part.body.to_s
    assert_match "R$ 600,00", mail.text_part.body.to_s
    ENV.delete("SMTP_ADDRESS")

    get "/api/v1/report", headers: auth_headers(@owner), params: { on: @day.iso8601 }
    assert json["auto_complete"]
    assert_equal 2, json["to_review"]
    post "/api/v1/report/review", headers: auth_headers(@owner), params: { on: @day.iso8601 }, as: :json
    assert_equal 2, json["reviewed"]
    get "/api/v1/report", headers: auth_headers(@owner), params: { on: @day.iso8601 }
    assert_equal 0, json["to_review"]
  end
end
