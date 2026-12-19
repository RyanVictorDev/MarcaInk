module AbacatePay
  # Cria a cobrança de assinatura de um estúdio para um plano.
  # O plano NÃO muda aqui: fica em `pending_plan` até o webhook confirmar o pagamento.
  class Checkout
    def initialize(studio, owner, client: AbacatePay.client)
      @studio = studio
      @owner = owner
      @client = client
    end

    def call(plan)
      product_id = Plans.ensure_product!(plan, client: @client)
      customer_id = ensure_customer!

      checkout = @client.post("/subscriptions/create", {
        items: [ { id: product_id, quantity: 1 } ],
        methods: [ "CARD" ],
        customerId: customer_id,
        externalId: "studio-#{@studio.id}-#{plan}-#{SecureRandom.hex(4)}",
        returnUrl: "#{MailSettings.web_origin}/app/assinatura?checkout=voltou",
        completionUrl: "#{MailSettings.web_origin}/app/assinatura?checkout=pago",
        metadata: { studio_id: @studio.id.to_s, plan: plan }
      })

      @studio.update!(pending_plan: plan, abacate_checkout_id: checkout["id"])
      checkout["url"]
    end

    private

    def ensure_customer!
      return @studio.abacate_customer_id if @studio.abacate_customer_id.present?

      customer = @client.post("/customers/create", {
        email: @owner.email,
        name: @owner.name.presence || @studio.name,
        metadata: { studio_id: @studio.id.to_s, studio: @studio.name.to_s }
      }.compact)
      @studio.update!(abacate_customer_id: customer["id"])
      customer["id"]
    end
  end
end
