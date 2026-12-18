ENV["RAILS_ENV"] ||= "test"
ENV["JWT_SECRET"] ||= "test-secret"
require_relative "../config/environment"
require "rails/test_help"

module MarcaInkTestHelpers
  # Monta um estúdio pronto para agendar: dono, tatuador, serviço e
  # funcionamento de segunda a sábado, das 10h às 19h.
  def create_studio(slug: "estudio-teste", plan: "studio", **attrs)
    studio = Studio.create!({
      name: "Estúdio Teste",
      slug: slug,
      subscription_status: "active",
      plan: plan,
      min_booking_hours: 0,
      buffer_minutes: 0,
      cancellation_hours: 24
    }.merge(attrs))
    (1..6).each do |dow|
      studio.working_hours.create!(day_of_week: dow, opens_at: "10:00", closes_at: "19:00")
    end
    studio
  end

  def create_user(studio, role: "artist", email: nil, password: "senha1234", **attrs)
    studio.users.create!({
      name: role == "owner" ? "Dona Teste" : "Tatuador #{SecureRandom.alphanumeric(4)}",
      email: email || "#{role}-#{SecureRandom.hex(3)}@teste.com",
      password: password,
      role: role,
      account_owner: role == "owner",
      bookable: true
    }.merge(attrs))
  end

  def create_service(studio, duration: 60)
    studio.services.create!(name: "Sessão teste", kind: "session", duration_minutes: duration, price_from_cents: 300_00)
  end

  def auth_headers(user)
    { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" }
  end

  def json
    JSON.parse(response.body)
  end

  # Próximo dia útil (segunda a sábado) no fuso do estúdio, daqui a alguns dias.
  def next_open_day(studio, days_ahead: 3)
    zone = ActiveSupport::TimeZone[studio.timezone]
    day = zone.today + days_ahead
    day += 1 while day.sunday?
    day
  end

  def local_time(studio, day, hour, min = 0)
    ActiveSupport::TimeZone[studio.timezone].local(day.year, day.month, day.day, hour, min)
  end
end

class ActiveSupport::TestCase
  include MarcaInkTestHelpers
  parallelize(workers: 1)
end

class ActionDispatch::IntegrationTest
  include MarcaInkTestHelpers

  setup { Throttled::STORE.clear }
end
