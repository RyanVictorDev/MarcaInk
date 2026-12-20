module AbacatePay
  # Aplica um evento de assinatura (já verificado) ao estúdio dono dele.
  class SubscriptionEvent
    attr_reader :studio, :subscription_to_cancel

    def initialize(type, data)
      @type = type
      @data = data.is_a?(Hash) ? data : {}
    end

    def call
      @studio = find_studio
      return :ignored unless @studio

      case @type
      when "subscription.completed" then activate!
      when "subscription.renewed" then renew!
      when "subscription.payment_failed" then payment_failed!
      when "subscription.cancelled" then cancel!
      else :ignored
      end
    end

    private

    def subscription_id
      @data.dig("subscription", "id").presence
    end

    def checkout
      @data["checkout"].is_a?(Hash) ? @data["checkout"] : {}
    end

    def metadata
      checkout["metadata"].is_a?(Hash) ? checkout["metadata"] : {}
    end

    def find_studio
      (subscription_id && Studio.find_by(abacate_subscription_id: subscription_id)) ||
        (checkout["id"].present? && Studio.find_by(abacate_checkout_id: checkout["id"])) ||
        studio_from_reference
    end

    # Último recurso: metadata/externalId que nós mesmos mandamos no checkout.
    def studio_from_reference
      id = metadata["studio_id"].presence || checkout["externalId"].to_s[/\Astudio-(\d+)-/, 1]
      Studio.find_by(id: id) if id
    end

    def paid_plan
      item = Array(checkout["items"]).first || {}
      [ metadata["plan"], Plans.plan_for_product(item["id"] || item["productId"]), @studio.pending_plan ]
        .find { |plan| Plans.valid?(plan) }
    end

    def current?
      subscription_id.present? && subscription_id == @studio.abacate_subscription_id
    end

    def activate!
      previous = @studio.abacate_subscription_id
      @subscription_to_cancel = previous if previous.present? && previous != subscription_id
      @studio.update!(
        plan: paid_plan || @studio.plan,
        pending_plan: nil,
        subscription_status: "active",
        abacate_subscription_id: subscription_id || previous,
        current_period_end: 1.month.from_now.to_date,
        trial_ends_at: nil,
        past_due_since: nil
      )
      :activated
    end

    def renew!
      return activate! if @studio.abacate_subscription_id.blank?
      return :ignored unless current?

      @studio.update!(subscription_status: "active", current_period_end: 1.month.from_now.to_date, past_due_since: nil)
      :renewed
    end

    # A primeira falha abre os dias de tolerância; novas tentativas que falham não reiniciam a conta.
    def payment_failed!
      return :ignored unless current?

      @studio.update!(subscription_status: "past_due", past_due_since: @studio.past_due_since || Time.current)
      :past_due
    end

    # A troca de plano cancela a assinatura antiga; esse cancelamento não
    # pode derrubar a nova, por isso só conta se for a assinatura atual.
    def cancel!
      return :ignored unless current?

      @studio.update!(subscription_status: "cancelled", pending_plan: nil)
      :cancelled
    end
  end
end
