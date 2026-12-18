require "test_helper"

class PasswordResetTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio
    @owner = create_user(@studio, role: "owner", email: "dona@teste.com")
  end

  def with_env(values)
    old = values.keys.index_with { |key| ENV[key] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    old.each { |key, value| ENV[key] = value }
  end

  test "por padrão não devolve o link na resposta" do
    with_env("ALLOW_PASSWORD_RESET_PREVIEW" => nil, "SMTP_ADDRESS" => nil) do
      post "/api/v1/auth/password/forgot", params: { email: "dona@teste.com" }, as: :json
    end
    assert_response :ok
    assert_nil json["preview"]
  end

  test "link troca a senha e só vale uma vez" do
    token = @owner.generate_token_for(:password_reset)
    post "/api/v1/auth/password/reset", params: { token: token, password: "novasenha99", password_confirmation: "novasenha99" }, as: :json
    assert_response :ok
    assert @owner.reload.authenticate("novasenha99")

    post "/api/v1/auth/password/reset", params: { token: token, password: "outrasenha1", password_confirmation: "outrasenha1" }, as: :json
    assert_response :unauthorized
  end

  test "preview só aparece quando ligado de propósito" do
    with_env("ALLOW_PASSWORD_RESET_PREVIEW" => "1", "SMTP_ADDRESS" => nil) do
      post "/api/v1/auth/password/forgot", params: { email: "dona@teste.com" }, as: :json
    end
    assert_equal 1, json["preview"].size
  end
end
