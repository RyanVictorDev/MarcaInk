require "test_helper"

class StudioSubscriptionTest < ActiveSupport::TestCase
  test "plano ativo segue liberado até alguns dias depois do fim do período" do
    studio = create_studio(current_period_end: Date.current - 2)
    assert studio.subscription_active?

    studio.update!(current_period_end: Date.current - (Studio::RENEWAL_GRACE_DAYS + 1))
    refute studio.subscription_active?
  end

  test "plano ativo sem data de fim continua liberado" do
    assert create_studio(current_period_end: nil).subscription_active?
  end

  test "no teste grátis dá para cadastrar a equipe; no Solo pago, só um" do
    studio = create_studio(subscription_status: "trialing", trial_ends_at: 10.days.from_now, plan: "solo")
    assert_equal Studio::TRIAL_ARTIST_LIMIT, studio.artist_limit

    studio.update!(subscription_status: "active")
    assert_equal 1, studio.artist_limit
  end
end
