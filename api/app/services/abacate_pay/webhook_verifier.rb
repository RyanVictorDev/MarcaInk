require "openssl"
require "base64"

module AbacatePay
  # Confere se um webhook veio mesmo do AbacatePay. Há dois formatos:
  #
  # 1. Legado (CLI `abacatepay listen` e endpoints antigos):
  #    - `?webhookSecret=...` na URL, igual ao secret cadastrado;
  #    - `X-Webhook-Signature`: HMAC-SHA256 do corpo cru com a chave pública
  #      do AbacatePay (a mesma para todas as contas), em base64.
  # 2. Standard Webhooks (endpoints novos): cabeçalhos `webhook-id`,
  #    `webhook-timestamp` e `webhook-signature` ("v1,<base64>"), HMAC-SHA256
  #    de "id.timestamp.corpo" com o secret (sem o prefixo "whsec_", em base64).
  #
  # Valores conferidos no SDK oficial @abacatepay/types 4.1.1.
  class WebhookVerifier
    SHARED_KEY = "t9dXRhHHo3yDEj5pVDYz0frf7q6bMKyMRmxxCPIPp3RCplBfXRxqlC6ZpiWmOqj4L63qEaeUOtrCI8P0VMUgo6iIga2ri9ogaHFs0WIIywSMg0q7RmBfybe1E5XJcfC4IW3alNqym0tXoAKkzvfEjZxV6bE0oG2zJrNNYmUCKZyV0KZ3JS8Votf9EAWWYdiDkMkpbMdPggfh1EqHlVkMiTady6jOR3hyzGEHrIz2Ret0xHKMbiqkr9HS1JhNHDX9".freeze
    TOLERANCE = 5.minutes

    Result = Struct.new(:ok, :format, :delivery_id, :reason, keyword_init: true)

    def self.secret
      ENV["ABACATEPAY_WEBHOOK_SECRET"].presence
    end

    def initialize(raw_body:, headers:, query_secret:, secret: self.class.secret)
      @raw = raw_body.to_s
      @headers = headers
      @query_secret = query_secret
      @secret = secret
    end

    def verify
      if header("webhook-signature").present?
        verify_standard
      elsif header("x-webhook-signature").present?
        verify_legacy
      else
        Result.new(ok: false, reason: "sem assinatura")
      end
    end

    private

    def header(name)
      @headers[name].presence || @headers["HTTP_#{name.upcase.tr('-', '_')}"].presence
    end

    def verify_legacy
      return Result.new(ok: false, reason: "secret não configurado") if @secret.blank?
      return Result.new(ok: false, reason: "secret da URL não confere") unless secure_equal?(@query_secret.to_s, @secret)

      expected = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", SHARED_KEY, @raw))
      return Result.new(ok: false, reason: "assinatura não confere") unless secure_equal?(header("x-webhook-signature"), expected)

      Result.new(ok: true, format: :legacy)
    end

    def verify_standard
      return Result.new(ok: false, reason: "secret não configurado") if @secret.blank?

      id = header("webhook-id")
      timestamp = header("webhook-timestamp").to_s
      return Result.new(ok: false, reason: "cabeçalhos incompletos") if id.blank? || timestamp !~ /\A\d+\z/
      return Result.new(ok: false, reason: "webhook expirado") if (Time.current.to_i - timestamp.to_i).abs > TOLERANCE

      key = @secret.start_with?("whsec_") ? Base64.decode64(@secret.delete_prefix("whsec_")) : @secret
      expected = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key, "#{id}.#{timestamp}.#{@raw}"))
      valid = header("webhook-signature").split(" ").any? do |entry|
        scheme, signature = entry.split(",", 2)
        scheme == "v1" && signature.present? && secure_equal?(signature, expected)
      end
      return Result.new(ok: false, reason: "assinatura não confere") unless valid

      Result.new(ok: true, format: :standard, delivery_id: id)
    end

    def secure_equal?(a, b)
      a.present? && b.present? && a.bytesize == b.bytesize && ActiveSupport::SecurityUtils.secure_compare(a, b)
    end
  end
end
