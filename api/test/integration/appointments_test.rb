require "test_helper"

class AppointmentsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio
    @owner = create_user(@studio, role: "owner")
    @artist = create_user(@studio)
    @other = create_user(@studio)
    @service = create_service(@studio)
    @day = next_open_day(@studio)
  end

  def create_appointment(artist:, hour:, **attrs)
    @studio.appointments.create!({
      artist: artist, service: @service, source: "manual",
      customer_name: "Cliente Teste", customer_phone: "11987654321",
      starts_at: local_time(@studio, @day, hour)
    }.merge(attrs))
  end

  def create_via_api(user, hour, **extra)
    post "/api/v1/appointments", headers: auth_headers(user), as: :json, params: {
      appointment: {
        artist_id: @artist.id, service_id: @service.id, starts_at: local_time(@studio, @day, hour).iso8601,
        customer_name: "Pedro Lima", customer_phone: "11987654321"
      }
    }.merge(extra)
  end

  test "avisa choque de horário e deixa encaixar se confirmar" do
    create_appointment(artist: @artist, hour: 14)
    create_via_api(@owner, 14)
    assert_response :conflict
    assert_equal 1, json["overlaps"].size

    create_via_api(@owner, 14, confirm_overlap: true)
    assert_response :created
  end

  test "reagendar para cima de outra sessão também avisa" do
    create_appointment(artist: @artist, hour: 14)
    moving = create_appointment(artist: @artist, hour: 11)

    patch "/api/v1/appointments/#{moving.id}", headers: auth_headers(@owner), as: :json,
      params: { appointment: { starts_at: local_time(@studio, @day, 14, 30).iso8601 } }
    assert_response :conflict
    assert_equal local_time(@studio, @day, 11), moving.reload.starts_at

    patch "/api/v1/appointments/#{moving.id}", headers: auth_headers(@owner), as: :json,
      params: { appointment: { starts_at: local_time(@studio, @day, 16).iso8601 } }
    assert_response :ok
  end

  test "reativar sessão cancelada num horário já ocupado avisa" do
    cancelled = create_appointment(artist: @artist, hour: 14, status: "cancelled")
    create_appointment(artist: @artist, hour: 14)

    patch "/api/v1/appointments/#{cancelled.id}", headers: auth_headers(@owner), as: :json,
      params: { appointment: { status: "confirmed" } }
    assert_response :conflict
  end

  test "tatuador só vê as próprias sessões" do
    mine = create_appointment(artist: @artist, hour: 11)
    theirs = create_appointment(artist: @other, hour: 11)

    get "/api/v1/appointments", headers: auth_headers(@artist), params: { period: "all" }
    ids = json["appointments"].map { |row| row["id"] }
    assert_includes ids, mine.id
    assert_not_includes ids, theirs.id

    get "/api/v1/appointments/#{theirs.id}", headers: auth_headers(@artist)
    assert_response :not_found
  end

  test "tatuador não marca sessão para outro tatuador" do
    post "/api/v1/appointments", headers: auth_headers(@artist), as: :json, params: {
      appointment: {
        artist_id: @other.id, service_id: @service.id, starts_at: local_time(@studio, @day, 15).iso8601,
        customer_name: "Pedro Lima", customer_phone: "11987654321"
      }
    }
    assert_response :created
    assert_equal @artist.id, json.dig("appointment", "artist", "id")
  end

  test "não marca sessão para tatuador desativado" do
    @other.update!(active: false)
    post "/api/v1/appointments", headers: auth_headers(@owner), as: :json, params: {
      appointment: {
        artist_id: @other.id, service_id: @service.id, starts_at: local_time(@studio, @day, 15).iso8601,
        customer_name: "Pedro Lima", customer_phone: "11987654321"
      }
    }
    assert_response :not_found
  end

  test "próximos esconde cancelada, mas o filtro de status mostra" do
    create_appointment(artist: @artist, hour: 11)
    create_appointment(artist: @artist, hour: 15, status: "cancelled")

    get "/api/v1/appointments", headers: auth_headers(@owner)
    assert_equal [ "confirmed" ], json["appointments"].map { |row| row["status"] }

    get "/api/v1/appointments", headers: auth_headers(@owner), params: { status: "cancelled" }
    assert_equal [ "cancelled" ], json["appointments"].map { |row| row["status"] }
  end

  test "hoje em diante mostra o dia inteiro, inclusive a sessão já concluída" do
    create_appointment(artist: @artist, hour: 10, status: "completed")
    create_appointment(artist: @artist, hour: 15)
    yesterday = @day - 1
    @studio.appointments.create!(artist: @artist, service: @service, source: "manual", status: "completed",
      customer_name: "Cliente Ontem", customer_phone: "11987654321", starts_at: local_time(@studio, yesterday, 10))

    travel_to local_time(@studio, @day, 13) do
      get "/api/v1/appointments", headers: auth_headers(@owner)
      assert_equal %w[completed confirmed], json["appointments"].map { |row| row["status"] }
    end
  end
end
