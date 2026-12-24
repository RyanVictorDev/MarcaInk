require "test_helper"

class PublicBookingTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio
    @artist = create_user(@studio, role: "owner")
    @service = create_service(@studio)
    @day = next_open_day(@studio)
  end

  def slots_for(day = @day, **extra)
    get "/api/v1/public/studios/#{@studio.slug}/slots",
      params: { artist_id: @artist.id, service_id: @service.id, from: day.iso8601, to: day.iso8601 }.merge(extra)
  end

  def book(starts_at, **customer)
    post "/api/v1/public/studios/#{@studio.slug}/book", params: {
      booking: {
        artist_id: @artist.id, service_id: @service.id, starts_at: starts_at.iso8601,
        customer_name: "Maria Silva", customer_email: "maria@email.com", customer_phone: "11987654321"
      }.merge(customer)
    }, as: :json
  end

  test "lista os horários dentro do funcionamento" do
    slots_for
    assert_response :ok
    labels = json["slots"].map { |slot| Time.iso8601(slot["starts_at"]).in_time_zone(@studio.timezone).strftime("%H:%M") }
    assert_equal "10:00", labels.first
    assert_equal "18:00", labels.last
  end

  test "marca e bloqueia o mesmo horário para outra pessoa" do
    starts = local_time(@studio, @day, 14)
    book(starts)
    assert_response :created
    assert json.dig("appointment", "cancel_token").present?

    book(starts, customer_name: "Joana Souza", customer_email: "joana@email.com")
    assert_response :conflict
    assert_equal 1, @studio.appointments.count
  end

  test "guarda o local do corpo e o tamanho da tattoo" do
    book(local_time(@studio, @day, 15), tattoo_placement: "antebraco", tattoo_size: "media")
    assert_response :created
    appointment = @studio.appointments.last
    assert_equal "antebraco", appointment.tattoo_placement
    assert_equal "media", appointment.tattoo_size

    book(local_time(@studio, @day, 16), customer_name: "Joana Souza", tattoo_placement: "joelho-de-marte")
    assert_response :unprocessable_entity
  end

  test "recusa horário fora do funcionamento" do
    book(local_time(@studio, @day, 20))
    assert_response :conflict
  end

  test "marca sessão à noite no fuso do estúdio" do
    @studio.working_hours.where(day_of_week: @day.wday).update_all(closes_at: "23:30")
    starts = local_time(@studio, @day, 22) # 01h do dia seguinte em UTC
    book(starts)
    assert_response :created
  end

  test "limita o intervalo de datas pedido" do
    get "/api/v1/public/studios/#{@studio.slug}/slots",
      params: { artist_id: @artist.id, service_id: @service.id, from: @day.iso8601, to: (@day + 5.years).iso8601 }
    assert_response :ok
    last_day = json["slots"].map { |slot| Time.iso8601(slot["starts_at"]).to_date }.max
    assert last_day <= @day + 31
  end

  test "data inválida devolve 422, não 500" do
    slots_for(@day, from: "amanhã")
    assert_response :unprocessable_entity
  end

  test "estúdio com assinatura vencida não mostra horários nem aceita marcação" do
    @studio.update!(subscription_status: "cancelled")
    get "/api/v1/public/studios/#{@studio.slug}"
    assert_equal false, json.dig("studio", "booking_enabled")

    slots_for
    assert_empty json["slots"]

    book(local_time(@studio, @day, 14))
    assert_response :service_unavailable
  end

  test "cliente cancela pelo link e a equipe fica sabendo" do
    book(local_time(@studio, @day, 14))
    token = json.dig("appointment", "cancel_token")

    get "/api/v1/public/bookings/cancel/#{token}"
    assert_response :ok
    assert json.dig("appointment", "cancellable")

    post "/api/v1/public/bookings/cancel/#{token}"
    assert_response :ok
    appointment = Appointment.find_by!(cancel_token: token)
    assert_equal "cancelled", appointment.status
    assert Notification.exists?(appointment: appointment, kind: "cancellation")
    assert AuditEvent.exists?(subject_id: appointment.id, action: "appointment.status")

    # O horário volta a ficar livre.
    book(local_time(@studio, @day, 14), customer_email: "outra@email.com")
    assert_response :created
  end

  test "não cancela pelo link depois do prazo" do
    @studio.update!(cancellation_hours: 24 * 30)
    book(local_time(@studio, @day, 14))
    token = json.dig("appointment", "cancel_token")

    post "/api/v1/public/bookings/cancel/#{token}"
    assert_response :unprocessable_entity
    assert_equal "confirmed", Appointment.find_by!(cancel_token: token).status
  end

  test "e-mail só é obrigatório quando o envio de e-mail está ligado" do
    book(local_time(@studio, @day, 14), customer_email: "")
    assert_response :created
    book(local_time(@studio, @day, 10), customer_email: "incompleto@")
    assert_response :unprocessable_entity

    ENV["SMTP_ADDRESS"] = "smtp.example.com"
    book(local_time(@studio, @day, 10), customer_email: "")
    assert_response :unprocessable_entity
  ensure
    ENV.delete("SMTP_ADDRESS")
  end

  test "limita tentativas de marcação" do
    40.times { |i| book(local_time(@studio, @day, 10) + (i * 30).minutes) }
    book(local_time(@studio, @day, 16))
    assert_response :too_many_requests
  end

  test "link de cancelamento mostra o sinal já pago e o aviso leva o valor" do
    book(local_time(@studio, @day, 14))
    appointment = Appointment.find_by!(cancel_token: json.dig("appointment", "cancel_token"))
    appointment.payments.create!(studio: @studio, user: @artist, amount_cents: 150_00, method: "pix", paid_at: Time.current)

    get "/api/v1/public/bookings/cancel/#{appointment.cancel_token}"
    assert_equal 150_00, json.dig("appointment", "paid_cents")

    post "/api/v1/public/bookings/cancel/#{appointment.cancel_token}"
    get "/api/v1/notifications", headers: auth_headers(@artist)
    cancel_note = json["notifications"].find { |note| note["kind"] == "cancellation" }
    assert_equal 150_00, cancel_note["paid_cents"]
  end

  test "tatuador fora do limite do plano não aparece no link nem recebe reserva" do
    extra = create_user(@studio, name: "Extra Fora")
    extra.update_columns(created_at: 1.minute.from_now)
    @studio.update!(subscription_status: "active", plan: "solo", current_period_end: 20.days.from_now)
    get "/api/v1/public/studios/#{@studio.slug}"
    refute_includes json["artists"].map { |artist| artist["id"] }, extra.id

    book(local_time(@studio, @day, 15), artist_id: extra.id)
    assert_response :not_found
  end
end
