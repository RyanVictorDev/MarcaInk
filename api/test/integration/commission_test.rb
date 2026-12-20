require "test_helper"

class CommissionTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio
    @owner = create_user(@studio, role: "owner")
    @lead = create_user(@studio, role: "lead")
    @artist = create_user(@studio, name: "Léo Traço")
    service = create_service(@studio)
    @appointment = @studio.appointments.create!(
      artist: @artist, service: service, source: "manual", customer_name: "Cliente Teste",
      customer_phone: "11987654321", starts_at: 1.hour.ago
    )
  end

  def set_commission(user, artist, value)
    patch "/api/v1/artists/#{artist.id}", headers: auth_headers(user), as: :json,
      params: { artist: { name: artist.name, email: artist.email, commission_percent: value } }
  end

  test "dono define a comissão e o caixa mostra quanto fica para cada um" do
    set_commission(@owner, @artist, 40)
    assert_response :success
    assert_equal 40, json.dig("artist", "commission_percent")

    @appointment.payments.create!(studio: @studio, user: @owner, amount_cents: 65_00, method: "pix", paid_at: Time.current)
    get "/api/v1/report", headers: auth_headers(@owner)
    row = json["by_artist"].find { |item| item["artist_id"] == @artist.id }
    assert_equal 65_00, row["total_cents"]
    assert_equal 40, row["commission_percent"]
    assert_equal 26_00, row["commission_cents"]
  end

  test "responsável não muda a comissão" do
    set_commission(@lead, @artist, 90)
    assert_nil @artist.reload.commission_percent
  end

  test "recusa comissão fora de 0 a 100 e aceita limpar" do
    set_commission(@owner, @artist, 120)
    assert_response :unprocessable_entity
    set_commission(@owner, @artist, 30)
    set_commission(@owner, @artist, "")
    assert_nil @artist.reload.commission_percent
  end
end
