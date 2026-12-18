class JsonWebToken
  EXPIRY = 14.days

  # O token carrega uma marca da senha atual. Quando a senha muda, a marca
  # muda junto e todos os tokens antigos deixam de valer.
  def self.encode(user)
    payload = { sub: user.id, pwd: password_mark(user), exp: EXPIRY.from_now.to_i }
    JWT.encode(payload, secret, "HS256")
  end

  def self.decode(token)
    return nil if token.blank?

    body = JWT.decode(token, secret, true, algorithm: "HS256").first
    return nil if body["purpose"].present? || body["sub"].blank?

    user = User.find_by(id: body["sub"], active: true)
    return nil unless user
    return nil unless ActiveSupport::SecurityUtils.secure_compare(body["pwd"].to_s, password_mark(user))

    user
  rescue JWT::DecodeError
    nil
  end

  def self.encode_choice(user_ids)
    payload = { purpose: "studio_choice", users: user_ids, exp: 5.minutes.from_now.to_i }
    JWT.encode(payload, secret, "HS256")
  end

  def self.decode_choice(token)
    body = JWT.decode(token.to_s, secret, true, algorithm: "HS256").first
    return [] unless body["purpose"] == "studio_choice"

    Array(body["users"]).map(&:to_i).uniq
  rescue JWT::DecodeError
    []
  end

  def self.password_mark(user)
    OpenSSL::HMAC.hexdigest("SHA256", secret, "pwd:#{user.id}:#{user.password_digest}").first(16)
  end

  def self.secret
    ENV["JWT_SECRET"].presence || Rails.application.secret_key_base
  end
end
