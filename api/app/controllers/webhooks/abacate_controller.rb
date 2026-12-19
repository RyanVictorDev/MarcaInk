module Webhooks
  # Recebe os eventos do AbacatePay. Só aceita o que vier assinado:
  # secret na URL + HMAC (formato legado/CLI) ou Standard Webhooks.
  class AbacateController < ApplicationController
    def create
      raw = request.raw_post
      verification = AbacatePay::WebhookVerifier.new(
        raw_body: raw, headers: request.headers, query_secret: params[:webhookSecret]
      ).verify
      unless verification.ok
        Rails.logger.warn("[abacatepay] webhook recusado: #{verification.reason}")
        return head :unauthorized
      end

      payload = JSON.parse(raw)
      return head :bad_request unless payload.is_a?(Hash)

      event_type = payload["event"].presence || payload["type"].presence || "unknown"
      event_id = verification.delivery_id.presence || payload["id"].presence || Digest::SHA256.hexdigest(raw)
      handler = AbacatePay::SubscriptionEvent.new(event_type, payload["data"])

      AbacateWebhookEvent.transaction do
        event = AbacateWebhookEvent.lock.find_by(event_id: event_id)
        return head :ok if event&.processed_at.present?

        event ||= AbacateWebhookEvent.create!(event_id: event_id, event_type: event_type, payload: payload)
        handler.call if event_type.start_with?("subscription.")
        event.update!(processed_at: Time.current)
      end

      cancel_replaced_subscription(handler.subscription_to_cancel)
      head :ok
    rescue JSON::ParserError
      head :bad_request
    rescue ActiveRecord::RecordNotUnique
      head :ok
    end

    private

    # Depois de pagar o plano novo, a assinatura do plano antigo é cancelada
    # para não cobrar duas vezes.
    def cancel_replaced_subscription(id)
      return if id.blank? || !AbacatePay::Client.configured?

      AbacatePay.client.post("/subscriptions/cancel", { id: id })
    rescue AbacatePay::Error => e
      Rails.logger.error("[abacatepay] não cancelou a assinatura antiga #{id}: #{e.message}")
    end
  end
end
