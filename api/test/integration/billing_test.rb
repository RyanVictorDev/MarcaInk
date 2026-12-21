require "test_helper"

class BillingTest < ActionDispatch::IntegrationTest
  SECRET = "segredo-de-teste".freeze

  # Faz o papel da API do AbacatePay e guarda cada chamada.
  class FakeAbacate
    attr_reader :calls

    def initialize
      @calls = []
    end

    def get(path, query = {})
      @calls << [ :get, path, query ]
      raise AbacatePay::Error.new("Product not found", status: 404) if path == "/products/get"

      {}
    end

    def post(path, body = {}, query: {})
      @calls << [ :post, path, body ]
      case path
      when "/products/create" then { "id" => "prod_#{body[:externalId]}" }
      when "/customers/create" then { "id" => "cust_teste" }
      when "/subscriptions/create" then { "id" => "bill_#{@calls.size}", "url" => "https://app.abacatepay.com/pay/bill_#{@calls.size}" }
      when "/subscriptions/cancel" then { "id" => body[:id], "status" => "CANCELLED" }
      else {}
      end
    end

    def posted(path)
      @calls.select { |verb, p, _| verb == :post && p == path }
    end
  end

  setup do
    @studio = create_studio(plan: "solo", subscription_status: "trialing", trial_ends_at: 10.days.from_now)
    @owner = create_user(@studio, role: "owner")
    @fake = FakeAbacate.new
    AbacatePay.test_client = @fake
    @env_backup = ENV.to_h.slice("ABACATEPAY_API_KEY", "ABACATEPAY_WEBHOOK_SECRET")
    ENV["ABACATEPAY_API_KEY"] = "abc_dev_teste"
    ENV["ABACATEPAY_WEBHOOK_SECRET"] = SECRET
    Rails.cache.clear
  end

  teardown do
    AbacatePay.test_client = nil
    %w[ABACATEPAY_API_KEY ABACATEPAY_WEBHOOK_SECRET].each { |k| ENV[k] = @env_backup[k] }
  end

  def checkout(plan, user: @owner)
    post "/api/v1/billing/checkout", headers: auth_headers(user), as: :json, params: { plan: plan }
  end

  def event(type, subscription_id:, checkout_id: @studio.reload.abacate_checkout_id, plan: "pro", id: "log_#{SecureRandom.hex(6)}")
    {
      id: id, event: type, apiVersion: 2, devMode: true,
      data: {
        subscription: { id: subscription_id, amount: 199_00, currency: "BRL", method: "CARD", status: "ACTIVE", frequency: "MONTHLY" },
        customer: { id: "cust_teste", name: "Dona Teste", email: @owner.email, taxId: nil },
        checkout: { id: checkout_id, externalId: "studio-#{@studio.id}-#{plan}-abcd", metadata: { studio_id: @studio.id.to_s, plan: plan },
                    items: [ { id: "prod_marcaink-#{plan}-mensal", quantity: 1 } ] }
      }
    }.to_json
  end

  def send_legacy(body, secret: SECRET, signature: nil)
    signature ||= Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", AbacatePay::WebhookVerifier::SHARED_KEY, body))
    post "/webhooks/abacate?webhookSecret=#{secret}", params: body,
      headers: { "CONTENT_TYPE" => "application/json", "X-Webhook-Signature" => signature }
  end

  test "checkout cria produto, cliente e cobrança, sem mudar o plano antes de pagar" do
    checkout("pro")
    assert_response :success
    assert_equal "abacate", json["mode"]
    assert_match %r{\Ahttps://app\.abacatepay\.com/pay/}, json["checkout_url"]

    sub = @fake.posted("/subscriptions/create").last[2]
    assert_equal [ { id: "prod_marcaink-pro-mensal", quantity: 1 } ], sub[:items]
    assert_equal "cust_teste", sub[:customerId]
    assert_equal({ studio_id: @studio.id.to_s, plan: "pro" }, sub[:metadata])
    assert_equal 199_00, @fake.posted("/products/create").last[2][:price]

    @studio.reload
    assert_equal "solo", @studio.plan, "plano só muda depois do pagamento"
    assert_equal "pro", @studio.pending_plan
    assert_equal "trialing", @studio.subscription_status
  end

  test "recusa plano inventado e quem não é dono" do
    checkout("diamante")
    assert_response :unprocessable_content
    @studio.update!(plan: "studio")
    checkout("pro", user: create_user(@studio))
    assert_response :forbidden
    assert_equal "studio", @studio.reload.plan
    assert_empty @fake.calls
  end

  test "pagamento confirmado aplica o plano e ativa a assinatura" do
    checkout("pro")
    send_legacy(event("subscription.completed", subscription_id: "subs_1"))
    assert_response :ok

    @studio.reload
    assert_equal "pro", @studio.plan
    assert_nil @studio.pending_plan
    assert_equal "active", @studio.subscription_status
    assert_equal "subs_1", @studio.abacate_subscription_id
    assert @studio.current_period_end > Date.current
  end

  test "webhook sem secret certo ou com assinatura errada é recusado" do
    checkout("pro")
    body = event("subscription.completed", subscription_id: "subs_1")
    send_legacy(body, secret: "chute")
    assert_response :unauthorized
    send_legacy(body, signature: Base64.strict_encode64("x" * 32))
    assert_response :unauthorized
    post "/webhooks/abacate?webhookSecret=#{SECRET}", params: body, headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :unauthorized
    assert_equal "solo", @studio.reload.plan
    assert_equal 0, AbacateWebhookEvent.count
  end

  test "corpo alterado depois de assinado é recusado" do
    checkout("pro")
    body = event("subscription.completed", subscription_id: "subs_1", plan: "solo")
    signature = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", AbacatePay::WebhookVerifier::SHARED_KEY, body))
    send_legacy(body.sub('"plan":"solo"', '"plan":"pro"'), signature: signature)
    assert_response :unauthorized
  end

  test "formato Standard Webhooks com whsec_ também é aceito" do
    raw_secret = SecureRandom.random_bytes(24)
    ENV["ABACATEPAY_WEBHOOK_SECRET"] = "whsec_#{Base64.strict_encode64(raw_secret)}"
    checkout("studio")
    body = JSON.parse(event("subscription.completed", subscription_id: "subs_9", plan: "studio")).except("id").merge("type" => "subscription.completed").to_json
    ts = Time.current.to_i.to_s
    sig = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", raw_secret, "msg_1.#{ts}.#{body}"))
    headers = { "CONTENT_TYPE" => "application/json", "webhook-id" => "msg_1", "webhook-timestamp" => ts, "webhook-signature" => "v1,#{sig}" }

    post "/webhooks/abacate", params: body, headers: headers.merge("webhook-timestamp" => (Time.current - 10.minutes).to_i.to_s)
    assert_response :unauthorized
    post "/webhooks/abacate", params: body, headers: headers
    assert_response :ok
    assert_equal "studio", @studio.reload.plan
  end

  test "evento repetido é processado uma vez só" do
    checkout("pro")
    body = event("subscription.completed", subscription_id: "subs_1", id: "log_repetido")
    2.times { send_legacy(body) }
    assert_response :ok
    assert_equal 1, AbacateWebhookEvent.where(event_id: "log_repetido").count
  end

  test "falha de cobrança deixa em atraso com tolerância e renovação reativa" do
    checkout("pro")
    send_legacy(event("subscription.completed", subscription_id: "subs_1"))
    send_legacy(event("subscription.payment_failed", subscription_id: "subs_1"))
    assert_equal "past_due", @studio.reload.subscription_status
    assert @studio.subscription_active?, "o link segue no ar nos dias de tolerância"
    travel(Studio::PAST_DUE_GRACE_DAYS.days + 1.hour) { refute @studio.reload.subscription_active? }
    send_legacy(event("subscription.renewed", subscription_id: "subs_1"))
    assert_equal "active", @studio.reload.subscription_status
  end

  test "troca de plano cancela a assinatura antiga sem derrubar a nova" do
    checkout("studio")
    send_legacy(event("subscription.completed", subscription_id: "subs_old", plan: "studio"))
    checkout("pro")
    send_legacy(event("subscription.completed", subscription_id: "subs_new", plan: "pro"))

    assert_equal [ { id: "subs_old" } ], @fake.posted("/subscriptions/cancel").map(&:last)
    send_legacy(event("subscription.cancelled", subscription_id: "subs_old", plan: "studio"))
    @studio.reload
    assert_equal "pro", @studio.plan
    assert_equal "active", @studio.subscription_status
    assert_equal "subs_new", @studio.abacate_subscription_id
  end

  test "cancelar mantém acesso até o fim do período pago" do
    checkout("pro")
    send_legacy(event("subscription.completed", subscription_id: "subs_1"))
    post "/api/v1/billing/cancel", headers: auth_headers(@owner), as: :json
    assert_response :success
    assert_equal [ { id: "subs_1" } ], @fake.posted("/subscriptions/cancel").map(&:last)
    @studio.reload
    assert_equal "cancelled", @studio.subscription_status
    assert @studio.subscription_active?
    travel 32.days do
      refute @studio.reload.subscription_active?
    end
  end

  test "sem chave do AbacatePay, modo demonstração ativa na hora (fora de produção)" do
    ENV["ABACATEPAY_API_KEY"] = nil
    checkout("studio")
    assert_response :success
    assert_equal "mock", json["mode"]
    assert_equal "studio", @studio.reload.plan
    assert_equal "active", @studio.subscription_status
    assert_empty @fake.calls
  end

  test "erro do AbacatePay vira mensagem amigável" do
    def @fake.post(*) = raise(AbacatePay::Error.new("AbacatePay: boom", status: 500))
    checkout("pro")
    assert_response :bad_gateway
    assert_match(/Não foi possível abrir o pagamento/, json["error"])
    assert_nil @studio.reload.pending_plan
  end
end
