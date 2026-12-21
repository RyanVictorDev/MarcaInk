# Acesso do cliente a "Meus horários" sem senha: um código por e-mail.
class CustomerAccessCode < ApplicationRecord
  TTL = 15.minutes
  MAX_ATTEMPTS = 5

  belongs_to :studio

  def self.issue!(studio:, email:)
    code = format("%06d", SecureRandom.random_number(1_000_000))
    record = create!(studio: studio, email: email, code_digest: digest(code), expires_at: TTL.from_now)
    [ record, code ]
  end

  def self.digest(code)
    OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, code.to_s)
  end

  # Confere o código; cada erro conta uma tentativa e, passando do limite, o código morre.
  def redeem!(code)
    return false if used_at || expires_at < Time.current || attempts >= MAX_ATTEMPTS

    if ActiveSupport::SecurityUtils.secure_compare(code_digest, self.class.digest(code.to_s.gsub(/\D/, "")))
      update!(used_at: Time.current)
      true
    else
      increment!(:attempts)
      false
    end
  end
end
