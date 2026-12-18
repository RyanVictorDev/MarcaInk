# Liga o SMTP a partir das variáveis do .env. Sem SMTP_ADDRESS, nenhum e-mail sai.
module MailSettings
  def self.configured?
    ENV["SMTP_ADDRESS"].present?
  end

  def self.from
    ENV["MAIL_FROM"].presence || "MarcaInk <nao-responda@marcaink.app>"
  end

  def self.web_origin
    ENV.fetch("WEB_ORIGIN", "http://127.0.0.1:3042").to_s.chomp("/")
  end
end

if MailSettings.configured? && !Rails.env.test?
  Rails.application.config.action_mailer.delivery_method = :smtp
  Rails.application.config.action_mailer.smtp_settings = {
    address: ENV["SMTP_ADDRESS"],
    port: ENV.fetch("SMTP_PORT", 587).to_i,
    user_name: ENV["SMTP_USERNAME"].presence,
    password: ENV["SMTP_PASSWORD"].presence,
    authentication: ENV["SMTP_USERNAME"].present? ? :plain : nil,
    enable_starttls_auto: true
  }.compact
end
