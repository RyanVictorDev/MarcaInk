require "test_helper"

class AuthTest < ActionDispatch::IntegrationTest
  setup do
    @studio = create_studio
    @owner = create_user(@studio, role: "owner", email: "dona@teste.com")
  end

  test "entra com e-mail e senha" do
    post "/api/v1/auth/login", params: { email: "DONA@teste.com ", password: "senha1234" }, as: :json
    assert_response :ok
    get "/api/v1/auth/me", headers: { "Authorization" => "Bearer #{json["token"]}" }
    assert_response :ok
  end

  test "senha errada devolve 401" do
    post "/api/v1/auth/login", params: { email: "dona@teste.com", password: "errada123" }, as: :json
    assert_response :unauthorized
  end

  test "limita tentativas de login" do
    10.times { post "/api/v1/auth/login", params: { email: "dona@teste.com", password: "errada123" }, as: :json }
    post "/api/v1/auth/login", params: { email: "dona@teste.com", password: "senha1234" }, as: :json
    assert_response :too_many_requests
  end

  test "trocar a senha derruba os tokens antigos" do
    headers = auth_headers(@owner)
    @owner.update!(password: "novasenha99")
    get "/api/v1/auth/me", headers: headers
    assert_response :unauthorized
  end

  test "usuário desativado perde o acesso na hora" do
    artist = create_user(@studio)
    headers = auth_headers(artist)
    artist.update!(active: false)
    get "/api/v1/dashboard", headers: headers
    assert_response :unauthorized
  end
end
