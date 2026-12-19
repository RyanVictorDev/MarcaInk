require "net/http"
require "json"

module AbacatePay
  class Error < StandardError
    attr_reader :status

    def initialize(message, status: nil)
      super(message)
      @status = status
    end
  end

  # Cliente mínimo da API v2 do AbacatePay (https://api.abacatepay.com/v2).
  # Toda resposta vem no envelope { data, error }.
  class Client
    BASE_URL = "https://api.abacatepay.com/v2".freeze

    def self.configured?
      api_key.present?
    end

    def self.api_key
      ENV["ABACATEPAY_API_KEY"].presence
    end

    def initialize(api_key: self.class.api_key)
      raise Error, "ABACATEPAY_API_KEY não configurada" if api_key.blank?

      @api_key = api_key
    end

    def get(path, query = {})
      request(Net::HTTP::Get, path, query: query)
    end

    def post(path, body = {}, query: {})
      request(Net::HTTP::Post, path, body: body, query: query)
    end

    private

    def request(klass, path, body: nil, query: {})
      uri = URI("#{BASE_URL}#{path}")
      uri.query = URI.encode_www_form(query.compact) if query.present?
      req = klass.new(uri)
      req["Authorization"] = "Bearer #{@api_key}"
      req["Accept"] = "application/json"
      if body
        req["Content-Type"] = "application/json"
        req.body = JSON.generate(body)
      end

      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) do |http|
        http.request(req)
      end
      parsed = response.body.present? ? JSON.parse(response.body) : {}
      error = parsed["error"]
      unless response.is_a?(Net::HTTPSuccess) && error.blank?
        message = error.is_a?(Hash) ? (error["message"] || error.to_json) : error.presence || "HTTP #{response.code}"
        raise Error.new("AbacatePay: #{message}", status: response.code.to_i)
      end
      parsed["data"]
    rescue JSON::ParserError
      raise Error.new("AbacatePay: resposta inválida", status: response&.code.to_i)
    rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError => e
      raise Error, "AbacatePay fora do ar (#{e.class.name.demodulize})"
    end
  end
end
