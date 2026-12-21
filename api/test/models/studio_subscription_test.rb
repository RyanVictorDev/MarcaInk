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

  test "equipe maior que o plano: só os primeiros cadastrados ficam no link" do
    # A equipe foi montada no teste grátis; depois o dono assinou o Solo.
    studio = create_studio(subscription_status: "trialing", trial_ends_at: 5.days.from_now, plan: "solo")
    owner = create_user(studio, role: "owner", name: "Dono")
    owner.update_columns(account_owner: true, created_at: 3.days.ago)
    first = create_user(studio, name: "Primeiro")
    first.update_columns(created_at: 2.days.ago)
    second = create_user(studio, name: "Segundo")
    studio.update!(subscription_status: "active", current_period_end: 20.days.from_now)

    assert_equal [ owner ], studio.online_artists.to_a
    assert_equal [ first, second ].sort_by(&:id), studio.paused_artists.to_a.sort_by(&:id)

    studio.update!(plan: "studio")
    assert_equal 3, studio.online_artists.count
    assert_empty studio.paused_artists
  end
end
