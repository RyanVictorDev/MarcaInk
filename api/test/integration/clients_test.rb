require "test_helper"

class ClientsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio
    @owner = create_user(@studio, role: "owner")
    @artist = create_user(@studio)
    @other = create_user(@studio)
    @service = create_service(@studio)
  end

  def visit(artist:, phone:, name: "Lucas Andrade", starts_at:, status: "confirmed")
    @studio.appointments.create!(
      artist: artist, service: @service, source: "manual", customer_name: name,
      customer_phone: phone, starts_at: starts_at, status: status
    )
  end

  test "agrupa por WhatsApp e marca quem sumiu" do
    old = visit(artist: @artist, phone: "85999990001", starts_at: 60.days.ago, status: "completed")
    visit(artist: @artist, phone: "85999990001", starts_at: 45.days.ago, status: "completed")
    old.payments.create!(studio: @studio, user: @owner, amount_cents: 40_00, method: "pix", paid_at: 60.days.ago)
    visit(artist: @other, phone: "85999990002", name: "Bruno Lima", starts_at: 5.days.ago, status: "completed")
    visit(artist: @other, phone: "85999990002", name: "Bruno Lima", starts_at: 2.days.from_now)
    visit(artist: @other, phone: "85999990003", name: "Caio Souza", starts_at: 3.days.ago, status: "cancelled")

    get "/api/v1/clients", headers: auth_headers(@owner)
    assert_response :success
    clients = json["clients"].index_by { |client| client["phone"] }

    assert_equal %w[85999990001 85999990002], clients.keys.sort
    assert_equal 2, clients["85999990001"]["visits"]
    assert_equal 40_00, clients["85999990001"]["paid_cents"]
    assert clients["85999990001"]["away"]
    refute clients["85999990002"]["away"]
    assert clients["85999990002"]["next_at"].present?
  end

  test "tatuador só vê os próprios clientes" do
    visit(artist: @artist, phone: "85999990001", starts_at: 10.days.ago, status: "completed")
    visit(artist: @other, phone: "85999990002", name: "Bruno Lima", starts_at: 10.days.ago, status: "completed")

    get "/api/v1/clients", headers: auth_headers(@artist)
    assert_response :success
    assert_equal [ "85999990001" ], json["clients"].map { |client| client["phone"] }
  end

  test "busca por nome ou número" do
    visit(artist: @artist, phone: "85999990001", starts_at: 10.days.ago, status: "completed")
    visit(artist: @artist, phone: "85999990002", name: "Bruno Lima", starts_at: 10.days.ago, status: "completed")

    get "/api/v1/clients", params: { q: "bruno" }, headers: auth_headers(@owner)
    assert_equal [ "Bruno Lima" ], json["clients"].map { |client| client["name"] }
    get "/api/v1/clients", params: { q: "0001" }, headers: auth_headers(@owner)
    assert_equal [ "Lucas Andrade" ], json["clients"].map { |client| client["name"] }
  end

  test "pede login" do
    get "/api/v1/clients"
    assert_response :unauthorized
  end
end
