require "test_helper"

class PermissionsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio
    @owner = create_user(@studio, role: "owner")
    @lead = create_user(@studio, role: "lead")
    @artist = create_user(@studio)
  end

  test "tatuador não mexe em serviços, funcionamento nem equipe" do
    post "/api/v1/services", headers: auth_headers(@artist), as: :json,
      params: { service: { name: "Flash", kind: "session", duration_minutes: 60 } }
    assert_response :forbidden

    patch "/api/v1/studio", headers: auth_headers(@artist), as: :json, params: { studio: { buffer_minutes: 30 } }
    assert_response :forbidden

    get "/api/v1/artists", headers: auth_headers(@artist)
    assert_response :forbidden
  end

  test "responsável não promove ninguém" do
    post "/api/v1/artists", headers: auth_headers(@lead), as: :json,
      params: { artist: { name: "Novo Nome", email: "novo@teste.com", role: "lead" } }
    assert_response :forbidden
  end

  test "dados de outro estúdio não aparecem" do
    other_studio = create_studio(slug: "outro-estudio")
    stranger = create_user(other_studio, role: "owner")
    service = create_service(@studio)
    appointment = @studio.appointments.create!(
      artist: @artist, service: service, source: "manual", customer_name: "Cliente Teste",
      customer_phone: "11987654321", starts_at: 3.days.from_now
    )

    get "/api/v1/appointments/#{appointment.id}", headers: auth_headers(stranger)
    assert_response :not_found
  end

  test "configurações do estúdio não aceitam valores absurdos" do
    patch "/api/v1/studio", headers: auth_headers(@owner), as: :json, params: { studio: { buffer_minutes: -10 } }
    assert_response :unprocessable_entity

    patch "/api/v1/studio", headers: auth_headers(@owner), as: :json, params: { studio: { min_booking_hours: 5000 } }
    assert_response :unprocessable_entity
  end
end
