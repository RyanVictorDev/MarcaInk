require "test_helper"

class PaymentsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio
    @owner = create_user(@studio, role: "owner")
    @artist = create_user(@studio)
    @other = create_user(@studio)
    service = create_service(@studio)
    @appointment = @studio.appointments.create!(
      artist: @artist, service: service, source: "manual", customer_name: "Cliente Teste",
      customer_phone: "11987654321", starts_at: 2.days.from_now
    )
  end

  def pay(user, appointment, **payment)
    post "/api/v1/appointments/#{appointment.id}/payments", headers: auth_headers(user), as: :json,
      params: { payment: { amount_cents: 150_00, method: "pix" }.merge(payment) }
  end

  test "registra entrada, soma no total e grava auditoria" do
    pay(@owner, @appointment)
    assert_response :created
    assert_equal 150_00, json.dig("appointment", "paid_cents")
    assert_equal 1, json.dig("appointment", "payments").size
    assert AuditEvent.exists?(action: "payment.recorded", subject_id: @appointment.id)
  end

  test "recusa forma de pagamento inválida e valor negativo" do
    pay(@owner, @appointment, method: "bitcoin")
    assert_response :unprocessable_entity
    pay(@owner, @appointment, amount_cents: -5)
    assert_response :unprocessable_entity
    assert_equal 0, @appointment.payments.count
  end

  test "tatuador não lança pagamento na sessão de outro" do
    pay(@other, @appointment)
    assert_response :not_found
  end

  test "relatório soma por forma de pagamento" do
    pay(@owner, @appointment, amount_cents: 100_00, method: "pix")
    pay(@owner, @appointment, amount_cents: 50_00, method: "cash")
    get "/api/v1/report", headers: auth_headers(@owner)
    assert_equal 150_00, json["total_cents"]
    assert_equal 100_00, json.dig("by_method", "pix")
    assert_equal 50_00, json.dig("by_method", "cash")
  end
end
