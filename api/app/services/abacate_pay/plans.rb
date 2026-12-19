module AbacatePay
  # Planos do MarcaInk e o produto de assinatura correspondente no AbacatePay.
  # O produto é procurado pelo externalId e criado se ainda não existir, então
  # a mesma configuração serve para o sandbox e para a produção.
  module Plans
    CATALOG = {
      "solo" => { name: "MarcaInk Solo", price_cents: 69_00, artists: 1 },
      "studio" => { name: "MarcaInk Studio", price_cents: 129_00, artists: 5 },
      "pro" => { name: "MarcaInk Pro", price_cents: 199_00, artists: nil }
    }.freeze

    module_function

    def valid?(plan)
      CATALOG.key?(plan.to_s)
    end

    def external_id(plan)
      "marcaink-#{plan}-mensal"
    end

    def plan_for_product(product_id_or_external_id)
      return if product_id_or_external_id.blank?

      found = CATALOG.keys.find { |plan| external_id(plan) == product_id_or_external_id }
      found || CATALOG.keys.find { |plan| cached_product_id(plan) == product_id_or_external_id }
    end

    def ensure_product!(plan, client: AbacatePay.client)
      raise ArgumentError, "plano inválido: #{plan}" unless valid?(plan)

      cached = cached_product_id(plan)
      return cached if cached

      product = begin
        client.get("/products/get", externalId: external_id(plan))
      rescue Error => e
        raise unless e.status == 404 || e.message.match?(/not found|não encontrado/i)

        nil
      end
      product ||= client.post("/products/create", {
        externalId: external_id(plan),
        name: CATALOG[plan][:name],
        description: "Assinatura mensal do #{CATALOG[plan][:name]}",
        price: CATALOG[plan][:price_cents],
        currency: "BRL",
        cycle: "MONTHLY"
      })
      Rails.cache.write(cache_key(plan), product["id"], expires_in: 12.hours)
      product["id"]
    end

    def cached_product_id(plan)
      Rails.cache.read(cache_key(plan))
    end

    def cache_key(plan)
      "abacatepay/product/#{Client.api_key.to_s.first(12)}/#{plan}"
    end
  end
end
