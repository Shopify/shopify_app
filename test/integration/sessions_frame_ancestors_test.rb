# frozen_string_literal: true

require_relative "../test_helper"

module ShopifyApp
  class SessionsFrameAncestorsTest < ActionDispatch::IntegrationTest
    test "the login page of an embedded app can only be framed by Shopify" do
      get ShopifyApp.configuration.login_url

      assert_response :ok
      assert_equal "frame-ancestors https://*.myshopify.com https://admin.shopify.com",
        response.headers["Content-Security-Policy"]
      assert_not_includes response.headers, "X-Frame-Options"
    end

    test "the session token page of an embedded app can only be framed by the shop and Shopify" do
      get "/patch_shopify_id_token", params: { shop: "my-shop.myshopify.com" }

      assert_response :ok
      assert_equal "frame-ancestors https://my-shop.myshopify.com https://admin.shopify.com",
        response.headers["Content-Security-Policy"]
      assert_not_includes response.headers, "X-Frame-Options"
    end

    test "the session token page accepts a shopify-reload that is a path on the app" do
      ["/", "/app?shop=my-shop.myshopify.com&embedded=1", "/settings#billing"].each do |shopify_reload|
        get "/patch_shopify_id_token", params: { shop: "my-shop.myshopify.com", "shopify-reload" => shopify_reload }

        assert_response :ok, shopify_reload
      end
    end

    test "the session token page responds with 400 to a shopify-reload that is not a path on the app" do
      [
        "https://example.com/page",
        "//example.com/page",
        "/\\example.com/page",
        "/\t/example.com/page",
        "/app\npage",
        "app/dashboard",
        "javascript:void(0)",
        "",
      ].each do |shopify_reload|
        get "/patch_shopify_id_token", params: { shop: "my-shop.myshopify.com", "shopify-reload" => shopify_reload }

        assert_response :bad_request, shopify_reload.inspect
      end
    end

    test "the session token page responds with 400 to a shopify-reload that has no value" do
      get "/patch_shopify_id_token?shop=my-shop.myshopify.com&shopify-reload"
      assert_response :bad_request

      get "/patch_shopify_id_token?shop=my-shop.myshopify.com&shopify-reload="
      assert_response :bad_request
    end

    test "the session token page check rejects a shopify-reload that is not valid UTF-8" do
      controller = ShopifyApp::SessionsController.new
      controller.stubs(:request).returns(stub(query_string: "shop=my-shop.myshopify.com&shopify-reload=%2Fapp%FF"))

      assert_not controller.send(:shopify_reload_path_valid?)
    end

    test "the session token page check reads only & as a separator between params" do
      controller = ShopifyApp::SessionsController.new
      controller.stubs(:request).returns(
        stub(query_string: "shop=my-shop.myshopify.com&shopify-reload=%2Fapp;shopify-reload=%2Fother"),
      )

      assert controller.send(:shopify_reload_path_valid?)
    end

    test "the session token page responds with 400 to a repeated shopify-reload" do
      get "/patch_shopify_id_token?shop=my-shop.myshopify.com&shopify-reload=%2Fapp&shopify-reload=%2Fsettings"
      assert_response :bad_request

      get "/patch_shopify_id_token?shop=my-shop.myshopify.com&shopify-reload=%2Fapp&shopify%2Dreload"
      assert_response :bad_request
    end

    test "the session token page ignores a shop param that is not a shop domain" do
      get "/patch_shopify_id_token", params: { shop: "attacker.example" }

      assert_response :ok
      assert_equal "frame-ancestors https://*.myshopify.com https://admin.shopify.com",
        response.headers["Content-Security-Policy"]
    end

    test "the session token page ignores a shop param with characters that aren't valid in a hostname" do
      get "/patch_shopify_id_token", params: { shop: "attacker.example;.myshopify.com" }

      assert_response :ok
      assert_equal "frame-ancestors https://*.myshopify.com https://admin.shopify.com",
        response.headers["Content-Security-Policy"]
    end

    test "the session token page of an embedded app can be framed by the shop param when the session has another shop" do
      ShopifyApp::SessionRepository.stubs(:load_session).returns(mock_session(shop: "other-shop.myshopify.com"))
      ShopifyAPI::Utils::SessionUtils.stubs(:current_session_id).returns("1")

      get "/patch_shopify_id_token", params: { shop: "my-shop.myshopify.com" }

      assert_response :ok
      assert_equal "frame-ancestors https://my-shop.myshopify.com https://admin.shopify.com",
        response.headers["Content-Security-Policy"]
    end

    test "the login page of a non-embedded app keeps X-Frame-Options and names no frame ancestors" do
      ShopifyApp.configuration.embedded_app = false

      get ShopifyApp.configuration.login_url

      assert_response :ok
      assert_equal "SAMEORIGIN", response.headers["X-Frame-Options"]
      assert_no_match(/frame-ancestors/, response.headers["Content-Security-Policy"].to_s)
    end

    test "the session token page of a non-embedded app keeps X-Frame-Options and names no frame ancestors" do
      ShopifyApp.configuration.embedded_app = false

      get "/patch_shopify_id_token", params: { shop: "my-shop.myshopify.com" }

      assert_response :ok
      assert_equal "SAMEORIGIN", response.headers["X-Frame-Options"]
      assert_no_match(/frame-ancestors/, response.headers["Content-Security-Policy"].to_s)
    end
  end
end
