# Manda mensagens pela API oficial do WhatsApp (WhatsApp Cloud API, da Meta).
#
# Fica desligado até o .env ter WHATSAPP_TOKEN e WHATSAPP_PHONE_NUMBER_ID.
# Mensagem que a empresa inicia precisa de um modelo aprovado pela Meta;
# o nome dele vem de WHATSAPP_REMINDER_TEMPLATE (padrão: lembrete_agendamento).
require "net/http"

class WhatsappCloud
  API_VERSION = "v21.0".freeze

  def self.configured?
    ENV["WHATSAPP_TOKEN"].present? && ENV["WHATSAPP_PHONE_NUMBER_ID"].present?
  end

  def self.reminder_template
    ENV["WHATSAPP_REMINDER_TEMPLATE"].presence || "lembrete_agendamento"
  end

  # Número brasileiro guardado só com DDD + número vira 55DDDNÚMERO.
  def self.international(phone)
    digits = phone.to_s.gsub(/\D/, "")
    digits.start_with?("55") && digits.length >= 12 ? digits : "55#{digits}"
  end

  # Devolve true quando a Meta aceitou a mensagem.
  def send_template(to:, template:, params:, language: "pt_BR")
    uri = URI("https://graph.facebook.com/#{API_VERSION}/#{ENV.fetch("WHATSAPP_PHONE_NUMBER_ID")}/messages")
    body = {
      messaging_product: "whatsapp",
      to: self.class.international(to),
      type: "template",
      template: {
        name: template,
        language: { code: language },
        components: [ { type: "body", parameters: params.map { |value| { type: "text", text: value.to_s } } } ]
      }
    }
    request = Net::HTTP::Post.new(uri)
    request["Authorization"] = "Bearer #{ENV.fetch("WHATSAPP_TOKEN")}"
    request["Content-Type"] = "application/json"
    request.body = body.to_json

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 10) do |http|
      http.request(request)
    end
    return true if response.is_a?(Net::HTTPSuccess)

    Rails.logger.error("WhatsApp recusou a mensagem (#{response.code}): #{response.body.to_s.first(300)}")
    false
  rescue StandardError => error
    Rails.logger.error("Falha ao falar com o WhatsApp: #{error.class}: #{error.message}")
    false
  end
end
