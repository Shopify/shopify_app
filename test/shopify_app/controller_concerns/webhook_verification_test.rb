# frozen_string_literal: true

require_relative "../../test_helper"
require "action_controller"
require "action_controller/base"

class WebhookVerificationController < ActionController::Base
  self.allow_forgery_protection = true
  protect_from_forgery with: :exception

  include ShopifyApp::WebhookVerification

  def webhook_action
    head(:ok)
  end

  def shop_domain_action
    render(plain: shop_domain)
  end
end

class WebhookVerificationTest < ActionController::TestCase
  tests WebhookVerificationController

  setup do
    ShopifyApp.configure do |config|
      config.secret = "secret"
      config.old_secret = "old_secret"
    end
  end

  test "webhook verification doesn't blow up when old_secret is nil" do
    ShopifyApp.configuration.old_secret = nil

    with_application_test_routes do
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] = "invalid_hmac"
      post :webhook_action, params: { foo: "anything" }
      assert_response :unauthorized
    end
  end

  test "authorized requests should be successful" do
    with_application_test_routes do
      post_signed('{"foo":"anything"}', "secret")
      assert_response :ok
    end
  end

  test "authorized request validated with old secret should be successful" do
    with_application_test_routes do
      post_signed('{"foo":"anything"}', "old_secret")
      assert_response :ok
    end
  end

  test "signed request whose body is not a JSON object returns bad request" do
    with_application_test_routes do
      [false, true].each do |use_new_headers|
        [
          "foo=anything&shop=other.myshopify.com",
          "[1]",
          '"foo"',
          "not json",
          "{",
          ' {"foo":"anything"}',
          "\n{\"foo\":\"anything\"}",
          '/*=*/{"shop_domain":"other.myshopify.com"}/*&shop=mine.myshopify.com&~=*/',
        ].each do |body|
          post_signed(body, "secret", use_new_headers: use_new_headers)
          assert_response :bad_request
        end
      end
    end
  end

  test "un-verified request returns unauthorized" do
    with_application_test_routes do
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] = "invalid_hmac"
      post :webhook_action, params: { foo: anything }
      assert_response :unauthorized
    end
  end

  test "request without an hmac header returns unauthorized" do
    with_application_test_routes do
      post :webhook_action, params: { foo: "anything" }
      assert_response(:unauthorized)
    end
  end

  test "request with a blank hmac header returns unauthorized" do
    with_application_test_routes do
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] = ""
      post :webhook_action, params: { foo: "anything" }
      assert_response(:unauthorized)
    end
  end

  test "authorized request with new header format should be successful" do
    with_application_test_routes do
      post_signed('{"foo":"anything"}', "secret", use_new_headers: true)
      assert_response :ok
    end
  end

  test "un-verified request with new header format returns unauthorized" do
    with_application_test_routes do
      @request.headers["HTTP_SHOPIFY_HMAC_SHA256"] = "invalid_hmac"
      post :webhook_action, params: { foo: "anything" }
      assert_response :unauthorized
    end
  end

  test "new header format takes precedence when both headers present" do
    with_application_test_routes do
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] = "invalid_hmac"
      post_signed('{"foo":"anything"}', "secret", use_new_headers: true)
      assert_response :ok
    end
  end

  test "falls back to legacy header when new header not present" do
    with_application_test_routes do
      post_signed('{"foo":"anything"}', "secret")
      assert_response :ok
    end
  end

  test "shop_domain returns value from new header format" do
    with_application_test_routes do
      @request.headers["HTTP_SHOPIFY_SHOP_DOMAIN"] = "test-shop.myshopify.com"
      post_signed('{"foo":"anything"}', "secret", use_new_headers: true, action: :shop_domain_action)
      assert_equal "test-shop.myshopify.com", response.body
    end
  end

  test "shop_domain falls back to legacy header" do
    with_application_test_routes do
      @request.headers["HTTP_X_SHOPIFY_SHOP_DOMAIN"] = "legacy-shop.myshopify.com"
      post_signed('{"foo":"anything"}', "secret", action: :shop_domain_action)
      assert_equal "legacy-shop.myshopify.com", response.body
    end
  end

  test "shop_domain prefers new header over legacy header" do
    with_application_test_routes do
      @request.headers["HTTP_SHOPIFY_SHOP_DOMAIN"] = "new-shop.myshopify.com"
      @request.headers["HTTP_X_SHOPIFY_SHOP_DOMAIN"] = "legacy-shop.myshopify.com"
      post_signed('{"foo":"anything"}', "secret", use_new_headers: true, action: :shop_domain_action)
      assert_equal "new-shop.myshopify.com", response.body
    end
  end

  private

  def post_signed(body, secret, use_new_headers: false, action: :webhook_action)
    @request.headers["CONTENT_TYPE"] = "application/json"
    header_key = use_new_headers ? "HTTP_SHOPIFY_HMAC_SHA256" : "HTTP_X_SHOPIFY_HMAC_SHA256"
    @request.headers[header_key] = Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", secret, body))
    post action, body: body
  end

  def with_application_test_routes
    with_routing do |set|
      set.draw do
        post "/webhook_action" => "webhook_verification#webhook_action"
        post "/shop_domain_action" => "webhook_verification#shop_domain_action"
      end
      yield
    end
  end
end
