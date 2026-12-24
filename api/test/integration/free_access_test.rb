require "test_helper"

class FreeAccessTest < ActionDispatch::IntegrationTest
  setup do
    @saved = %w[ACESSO_LIBERADO ABACATEPAY_API_KEY TRUST_REAL_IP].index_with { |key| ENV[key] }
    ENV["ACESSO_LIBERADO"] = "1"
    ENV["ABACATEPAY_API_KEY"] = nil
    @studio = create_studio(plan: "solo", subscription_status: "trialing", trial_ends_at: 20.days.ago)
    @owner = create_user(@studio, role: "owner")
  end

  teardown { @saved.each { |key, value| ENV[key] = value } }

  test "teste vencido continua no ar e sem limite de equipe" do
    3.times { create_user(@studio) }
    assert @studio.subscription_active?
    assert_empty @studio.paused_artists

    get "/api/v1/billing", headers: auth_headers(@owner)
    assert json["billing"]["free_access"]
    assert json["billing"]["subscription_active"]

    get "/api/v1/public/studios/#{@studio.slug}"
    assert_response :ok
  end

  test "assinar não faz nada enquanto o acesso está liberado" do
    post "/api/v1/billing/checkout", params: { plan: "pro" }, headers: auth_headers(@owner), as: :json
    assert_response :unprocessable_content
    assert_equal "solo", @studio.reload.plan
  end

  test "com a chave do AbacatePay a cobrança normal volta" do
    ENV["ABACATEPAY_API_KEY"] = "abc_dev_teste"
    assert_not @studio.subscription_active?
    assert_equal 5, @studio.artist_limit
  end

  test "X-Real-IP só conta quando ligado" do
    request = ActionDispatch::TestRequest.create("HTTP_X_REAL_IP" => "203.0.113.9", "REMOTE_ADDR" => "198.51.100.1")
    ENV["TRUST_REAL_IP"] = nil
    assert_equal "198.51.100.1", Throttled.client_ip(request)
    ENV["TRUST_REAL_IP"] = "1"
    assert_equal "203.0.113.9", Throttled.client_ip(request)
  end
end
