# frozen_string_literal: true

require_relative "../test_helper"

module ShopifyApp
  class SessionsControllerFrameAncestorsTest < ActionDispatch::IntegrationTest
    setup do
      ShopifyApp.configuration.api_version = TEST_API_VERSION
      ShopifyApp::SessionRepository.shop_storage = ShopifyApp::InMemoryShopSessionStore
      ShopifyApp::SessionRepository.user_storage = nil
      ShopifyApp.configuration.new_embedded_auth_strategy = false
      ShopifyApp.configuration.myshopify_domain = "myshopify.com"
      ShopifyApp.configuration.unified_admin_domain = "shopify.com"
      ShopifyAppConfigurer.setup_context
    end

    test "#new sets frame-ancestors since it removes X-Frame-Options" do
      get "/login"

      assert_nil response.headers["X-Frame-Options"]
      csp_header = response.headers["Content-Security-Policy"]
      assert_not_nil csp_header
      assert_includes csp_header, "frame-ancestors"
      assert_includes csp_header, "*.myshopify.com"
      assert_includes csp_header, "admin.shopify.com"
    end

    test "#patch_shopify_id_token sets frame-ancestors for the requested shop" do
      get "/patch_shopify_id_token", params: { shop: "my-shop.myshopify.com" }

      assert_nil response.headers["X-Frame-Options"]
      csp_header = response.headers["Content-Security-Policy"]
      assert_not_nil csp_header
      assert_includes csp_header, "frame-ancestors"
      assert_includes csp_header, "my-shop.myshopify.com"
      assert_includes csp_header, "admin.shopify.com"
    end
  end
end
