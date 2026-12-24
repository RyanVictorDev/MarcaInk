module Api
  module V1
    class BillingController < ApplicationController
      before_action :authenticate!
      before_action :require_owner!
      before_action :require_billing!, only: :cancel

      def show
        render json: { billing: billing_json }
      end

      def checkout
        plan = params[:plan].to_s
        unless AbacatePay::Plans.valid?(plan)
          return render json: { error: "Plano inválido." }, status: :unprocessable_content
        end
        if current_studio.plan == plan && current_studio.subscription_status == "active" && current_studio.abacate_subscription_id.present?
          return render json: { error: "Esse já é o seu plano atual." }, status: :unprocessable_content
        end

        if Studio.free_access?
          return render json: { error: "Os planos não estão disponíveis no momento." }, status: :unprocessable_content
        end

        return mock_checkout(plan) unless AbacatePay::Client.configured?

        url = AbacatePay::Checkout.new(current_studio, current_user).call(plan)
        render json: { mode: "abacate", checkout_url: url, plan: plan }
      rescue AbacatePay::Error => e
        Rails.logger.error("[abacatepay] checkout falhou: #{e.message}")
        render json: { error: "Não foi possível abrir o pagamento agora. Tente de novo em instantes." }, status: :bad_gateway
      end

      def cancel
        AbacatePay.client.post("/subscriptions/cancel", { id: current_studio.abacate_subscription_id })
        current_studio.update!(subscription_status: "cancelled", pending_plan: nil)
        render json: { billing: billing_json, message: "Assinatura cancelada. O acesso segue até o fim do período pago." }
      rescue AbacatePay::Error => e
        Rails.logger.error("[abacatepay] cancelamento falhou: #{e.message}")
        render json: { error: "Não foi possível cancelar agora. Tente de novo em instantes." }, status: :bad_gateway
      end

      private

      def require_billing!
        return if AbacatePay::Client.configured? && current_studio.abacate_subscription_id.present?

        render json: { error: "Não há assinatura paga para cancelar." }, status: :unprocessable_content
      end

      # Sem chave do AbacatePay: ativa localmente para demonstração.
      # Em produção isso nunca acontece — sem chave, não há upgrade grátis.
      def mock_checkout(plan)
        if Rails.env.production?
          return render json: { error: "Pagamentos indisponíveis no momento." }, status: :service_unavailable
        end

        current_studio.update!(plan: plan, pending_plan: nil, subscription_status: "active", trial_ends_at: nil,
          current_period_end: 1.month.from_now.to_date)
        render json: {
          mode: "mock",
          message: "Modo demonstração: assinatura ativada sem cobrança. Configure ABACATEPAY_API_KEY para cobrar de verdade.",
          billing: billing_json
        }
      end

      def billing_json
        s = current_studio
        {
          plan: s.plan,
          pending_plan: s.pending_plan,
          subscription_status: s.subscription_status,
          subscription_active: s.subscription_active?,
          trial_ends_at: s.trial_ends_at,
          current_period_end: s.current_period_end,
          past_due_until: s.past_due_deadline,
          artist_count: s.artists.count,
          free_access: Studio.free_access?,
          paid: s.abacate_subscription_id.present?,
          provider: AbacatePay::Client.configured? ? "abacatepay" : "mock"
        }
      end
    end
  end
end
