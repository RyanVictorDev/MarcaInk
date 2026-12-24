require "test_helper"

class CalendarTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio(address: "Rua A, 10; sala 2")
    @artist = create_user(@studio)
    @service = create_service(@studio, duration: 60)
    starts_at = 3.days.from_now.change(hour: 15)
    @appointment = @studio.appointments.create!(artist: @artist, service: @service, starts_at: starts_at, ends_at: starts_at + 75.minutes,
      customer_name: "Joana Souza", customer_phone: "85987654321", customer_email: "joana@teste.com", status: "confirmed")
  end

  test "devolve o evento com a duração do serviço e lembretes" do
    get "/api/v1/public/bookings/calendar/#{@appointment.cancel_token}"
    assert_response :ok
    assert_equal "text/calendar", response.media_type
    assert_match(/^inline/, response.headers["Content-Disposition"])
    assert_includes response.body, "DTEND:#{(@appointment.starts_at + 60.minutes).utc.strftime('%Y%m%dT%H%M%SZ')}"
    assert_includes response.body, 'LOCATION:Rua A\, 10\; sala 2'
    assert_equal 2, response.body.scan("BEGIN:VALARM").size
    assert_not_includes response.body, "joana@teste.com"
  end

  test "código inventado ou horário cancelado não devolve nada" do
    get "/api/v1/public/bookings/calendar/inventado"
    assert_response :not_found
    @appointment.update_column(:status, "cancelled")
    get "/api/v1/public/bookings/calendar/#{@appointment.cancel_token}"
    assert_response :not_found
  end
end
