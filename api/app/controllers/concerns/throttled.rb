# Limite de tentativas por IP, com resposta em JSON.
#
# O Rails 8 já traz `rate_limit`, mas ele usa o Rails.cache. Em teste o cache é
# :null_store, então o limite nunca dispararia. Aqui usamos um store próprio:
# em produção, o mesmo cache da aplicação; em dev e teste, um MemoryStore.
module Throttled
  extend ActiveSupport::Concern

  STORE =
    if Rails.env.production?
      Rails.cache
    else
      ActiveSupport::Cache::MemoryStore.new
    end

  # Na Railway todo mundo chega pelo mesmo proxy, e sem isto os clientes dividiriam um limite só.
  # Ligue TRUST_REAL_IP só quando a API não tem endereço público: a borda preenche o X-Real-IP.
  def self.client_ip(request)
    real_ip = request.headers["X-Real-IP"].presence if ENV["TRUST_REAL_IP"] == "1"
    real_ip || request.remote_ip
  end

  class_methods do
    def throttle(to:, within:, only:, name: nil)
      rate_limit(
        to: to,
        within: within,
        only: only,
        name: name,
        by: -> { Throttled.client_ip(request) },
        store: STORE,
        with: -> { render json: { error: "Muitas tentativas. Espere um pouco e tente de novo." }, status: :too_many_requests }
      )
    end
  end
end
