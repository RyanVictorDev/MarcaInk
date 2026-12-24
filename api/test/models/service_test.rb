require "test_helper"

class ServiceTest < ActiveSupport::TestCase
  setup do
    @studio = Studio.create!(name: "Estúdio Teste", slug: "estudio-servicos")
    @service = @studio.services.create!(name: "Consulta de projeto", kind: "consultation", duration_minutes: 60, price_from_cents: 0)
  end

  def build(attrs = {})
    @studio.services.new({ name: "Consulta de projeto", kind: "session", duration_minutes: 60, price_from_cents: 0 }.merge(attrs))
  end

  test "não repete o nome de um serviço ativo, nem mudando maiúsculas e espaços" do
    repeated = build(name: " consulta  DE projeto ")
    assert_not repeated.valid?
    assert_includes repeated.errors[:name], "já está em uso por outro serviço"
  end

  test "o nome volta a ficar livre depois de excluir o serviço" do
    @service.update!(active: false)
    assert build.valid?
  end

  test "outro estúdio pode usar o mesmo nome" do
    other = Studio.create!(name: "Outro Estúdio", slug: "outro-servicos")
    assert other.services.new(name: "Consulta de projeto", kind: "session", duration_minutes: 60, price_from_cents: 0).valid?
  end

  test "quem já tinha nome repetido ainda edita o preço" do
    old = build
    old.save!(validate: false)
    assert old.reload.update(price_from_cents: 100_00)
  end

  test "preço acima do teto diz o valor máximo em reais" do
    expensive = build(name: "Fechamento", price_from_cents: 10_000_000)
    assert_not expensive.valid?
    assert_equal [ "Preço pode ser no máximo R$ 99.999,99" ], expensive.errors.full_messages
  end
end
