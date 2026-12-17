# frozen_string_literal: true

require_relative "../../test_helper"

class ScopesVerificationController < ActionController::Base
  include ShopifyApp::ShopAccessScopesVerification

  def index
    render(plain: "OK")
  end
end

class AuthenticatedScopesVerificationParentController < ActionController::Base
  include ShopifyApp::EnsureHasSession
end

class AuthenticatedScopesVerificationController < AuthenticatedScopesVerificationParentController
  include ShopifyApp::ShopAccessScopesVerification

  def index
    render(plain: "OK")
  end
end

class ScopesVerificationBeforeSessionParentController < ActionController::Base
  include ShopifyApp::ShopAccessScopesVerification
end

class ScopesVerificationBeforeSessionController < ScopesVerificationBeforeSessionParentController
  include ShopifyApp::EnsureHasSession

  def index
    render(plain: "OK")
  end
end

class ShopAccessScopesVerificationControllertest < ActionController::TestCase
  tests ScopesVerificationController

  setup do
    ShopifyApp.configuration.reauth_on_access_scope_changes = true
    @shopify_domain = "test-shop.myshopify.com"
    @host = "https://mock-host/admin"

    Rails.application.routes.draw do
      get "/", to: "scopes_verification#index"
    end
  end

  test "#login_on_scope_changes does nothing if shop scopes match" do
    mock_shop_scopes_match_strategy

    get :index, params: { shop: @shopify_domain, host: @host }

    assert_response :ok
  end

  test "#login_on_scope_changes redirects to login when scopes do not match" do
    mock_shop_scopes_mismatch_strategy

    get :index, params: { shop: @shopify_domain, host: @host }

    assert_redirected_to expected_redirect_url
  end

  test "#login_on_scope_changes checks the scopes of the shop param" do
    ShopifyApp::AccessScopes::ShopStrategy.expects(:update_access_scopes?).with(@shopify_domain).returns(false)

    get :index, params: { shop: @shopify_domain, host: @host }

    assert_response :ok
  end

  test "#current_shopify_domain is the shop param when the controller has no other current_shopify_domain" do
    mock_shop_scopes_match_strategy

    get :index, params: { shop: @shopify_domain, host: @host }

    assert_equal @shopify_domain, @controller.send(:current_shopify_domain)
  end

  private

  def expected_redirect_url
    login_url = URI(ShopifyApp.configuration.login_url)
    login_url.query = URI.encode_www_form(
      shop: @shopify_domain,
      host: @host,
      return_to: request.fullpath,
    )
    login_url.to_s
  end
end

class AuthenticatedShopAccessScopesVerificationControllerTest < ActionDispatch::IntegrationTest
  setup do
    ShopifyApp.configuration.reauth_on_access_scope_changes = true
    @shopify_domain = "test-shop.myshopify.com"
    ShopifyApp::SessionRepository.stubs(:load_session).returns(mock_session(shop: @shopify_domain))
    ShopifyAPI::Utils::SessionUtils.stubs(:current_session_id).returns("1")
    ShopifyAPI::Context.stubs(:activate_session)
    mock_shop_scopes_match_strategy
    mock_user_scopes_match_strategy

    Rails.application.routes.draw do
      get "/", to: "authenticated_scopes_verification#index"
      get "/scopes_before_session", to: "scopes_verification_before_session#index"
    end
  end

  ["/", "/scopes_before_session"].each do |path|
    test "#login_on_scope_changes checks the scopes of the session's shop on #{path}" do
      ShopifyApp::AccessScopes::ShopStrategy.stubs(:update_access_scopes?).returns(true)
      ShopifyApp::AccessScopes::ShopStrategy.stubs(:update_access_scopes?).with(@shopify_domain).returns(false)

      get path

      assert_response :ok
    end
  end

  test "frame-ancestors names the session's shop when the request has no shop param" do
    get "/"

    assert_response :ok
    assert_equal "frame-ancestors https://#{@shopify_domain} https://admin.shopify.com",
      response.headers["Content-Security-Policy"]
  end

  test "frame-ancestors names the session's shop when the shop param matches it" do
    get "/", params: { shop: @shopify_domain }

    assert_response :ok
    assert_equal "frame-ancestors https://#{@shopify_domain} https://admin.shopify.com",
      response.headers["Content-Security-Policy"]
  end
end
