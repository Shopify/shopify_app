# frozen_string_literal: true

require_relative "../test_helper"

module ShopifyApp
  class CallbackRedirectTest < ActionDispatch::IntegrationTest
    setup do
      ShopifyApp::SessionRepository.shop_storage = ShopifyApp::InMemoryShopSessionStore
      ShopifyApp::SessionRepository.user_storage = nil
      ShopifyApp::InMemoryShopSessionStore.clear
    end

    teardown do
      ShopifyApp::InMemoryShopSessionStore.clear
    end

    test "a rejected callback host reaches the login form without a redirect loop" do
      assert_rejected_callback_reaches_login
    end

    test "a rejected callback host does not retry a callback saved in return_to" do
      assert_rejected_callback_reaches_login(return_to: "/auth/shopify/callback")
    end

    private

    def assert_rejected_callback_reaches_login(return_to: nil)
      shop = "test-shop.myshopify.com"
      callback_params = {
        shop: shop,
        code: "code",
        state: "state",
        timestamp: "timestamp",
        host: Base64.strict_encode64("evil.example/admin"),
        hmac: "hmac",
      }

      ShopifyAPI::Auth::Oauth.expects(:begin_auth).never
      ShopifyAPI::Auth::Oauth.expects(:validate_auth_callback).once.returns({
        session: ShopifyAPI::Auth::Session.new(shop: shop, access_token: "token"),
        cookie: ShopifyAPI::Auth::Oauth::SessionCookie.new(value: "", expires: Time.now),
      })

      if return_to
        get ShopifyApp.configuration.login_url, params: { shop: shop, return_to: return_to }
        assert_equal return_to, request.session[:return_to]
      end

      get File.join("/", ShopifyApp.configuration.login_callback_url), params: callback_params
      assert_redirected_to ShopifyApp.configuration.root_url
      assert_nil request.session[:return_to]

      follow_redirect!
      assert_redirected_to ShopifyApp.configuration.login_url
      assert_empty request.query_parameters
      assert_nil request.session[:return_to]

      follow_redirect!
      assert_response :ok
      assert_empty request.query_parameters
      assert_nil response.headers["Location"]
      assert_select "form input[name=shop]"
    end
  end
end
