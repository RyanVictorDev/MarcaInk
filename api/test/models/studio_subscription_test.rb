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
end
