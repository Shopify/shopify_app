# frozen_string_literal: true

require_relative "../../test_helper"
require "shopify_app/test_helpers/webhook_verification_helper"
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
  include ShopifyApp::TestHelpers::WebhookVerificationHelper

  tests WebhookVerificationController

  setup do
    ShopifyApp.configure do |config|
      config.api_key = "test_api_key"
      config.secret = "secret"
      config.old_secret = "old_secret"
      config.webhook_key_id = nil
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

  test "rfc9421 valid classic webhook succeeds without legacy hmac" do
    with_application_test_routes do
      post_rfc9421_signed('{"foo":"anything"}', "secret", use_new_headers: false)
      assert_response :ok
    end
  end

  test "rfc9421 valid events webhook succeeds without legacy hmac" do
    with_application_test_routes do
      post_rfc9421_signed('{"foo":"anything"}', "secret", use_new_headers: true)
      assert_response :ok
    end
  end

  test "rfc9421 fresh retry with new timestamps succeeds" do
    with_application_test_routes do
      body = '{"id":42}'
      now = Time.now.to_i
      post_rfc9421_signed(body, "secret", created: now - 10, expires: now + 290)
      assert_response :ok

      post_rfc9421_signed(body, "secret", created: now, expires: now + 300)
      assert_response :ok
    end
  end

  test "rfc9421 old_secret rotation succeeds" do
    with_application_test_routes do
      post_rfc9421_signed('{"foo":"anything"}', "old_secret")
      assert_response :ok
    end
  end

  test "rfc9421 expired replay returns unauthorized even with valid legacy hmac" do
    with_application_test_routes do
      body = '{"foo":"anything"}'
      now = Time.now.to_i
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] =
        Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", "secret", body))
      post_rfc9421_signed(body, "secret", created: now - 600, expires: now - 300)
      assert_response :unauthorized
    end
  end

  test "rfc9421 tampered body returns unauthorized with no legacy fallback" do
    with_application_test_routes do
      signed_body = '{"foo":"original"}'
      tampered_body = '{"foo":"tampered"}'
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] =
        Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", "secret", tampered_body))
      set_rfc9421_headers(signed_body, "secret")
      post :webhook_action, body: tampered_body
      assert_response :unauthorized
    end
  end

  test "rfc9421 tampered shopify header returns unauthorized" do
    with_application_test_routes do
      body = '{"foo":"anything"}'
      set_rfc9421_headers(body, "secret")
      @request.headers["HTTP_X_SHOPIFY_TOPIC"] = "orders/cancelled"
      post :webhook_action, body: body
      assert_response :unauthorized
    end
  end

  test "rfc9421 reverse proxy host rewrite still succeeds" do
    with_application_test_routes do
      @request.headers["HTTP_HOST"] = "internal-proxy.local:3000"
      @request.headers["HTTP_X_FORWARDED_HOST"] = "public.example.com"
      post_rfc9421_signed('{"foo":"anything"}', "secret")
      assert_response :ok
    end
  end

  test "rfc9421 multi-entry dictionary with wba sig1 succeeds" do
    with_application_test_routes do
      body = '{"foo":"anything"}'
      set_rfc9421_headers(body, "secret")
      @request.headers["HTTP_SIGNATURE_INPUT"] += ', sig1=("@method" "content-digest");' \
        'created=1791396000;expires=1791396300;keyid="wba-key";tag="web-bot-auth"'
      @request.headers["HTTP_SIGNATURE"] += ", sig1=:AAAA:"
      post :webhook_action, body: body
      assert_response :ok
    end
  end

  test "wba sig1-only signature falls back to legacy hmac" do
    with_application_test_routes do
      @request.headers["HTTP_SIGNATURE_INPUT"] = 'sig1=("@method" "content-digest");' \
        'created=1791396000;expires=1791396300;keyid="wba-key";tag="web-bot-auth"'
      @request.headers["HTTP_SIGNATURE"] = "sig1=:AAAA:"
      post_signed('{"foo":"anything"}', "secret")
      assert_response :ok
    end
  end

  test "malformed signature-input fails closed even with valid legacy hmac" do
    with_application_test_routes do
      @request.headers["HTTP_SIGNATURE_INPUT"] = 'shopify-webhook=("unterminated'
      @request.headers["HTTP_SIGNATURE"] = "shopify-webhook=:AAAA:"
      post_signed('{"foo":"anything"}', "secret")
      assert_response :unauthorized
    end
  end

  test "rfc9421 enforces api_key as default keyid and honors webhook_key_id override" do
    with_application_test_routes do
      body = '{"foo":"anything"}'

      # Mismatched keyid rejected by default
      post_rfc9421_signed(body, "secret", key_id: "shop:snowdevil.myshopify.com")
      assert_response :unauthorized

      # Accepted when webhook_key_id override matches
      ShopifyApp.configuration.webhook_key_id = "shop:snowdevil.myshopify.com"
      post_rfc9421_signed(body, "secret", key_id: "shop:snowdevil.myshopify.com")
      assert_response :ok

      # Accepted for custom-secret webhooks with keyid="default"
      ShopifyApp.configuration.webhook_key_id = "default"
      post_rfc9421_signed(body, "secret", key_id: "default")
      assert_response :ok
    end
  end

  test "rfc9421 multi-entry dual-secret rotation matches shopify-webhook-2 by tag" do
    with_application_test_routes do
      ShopifyApp.configuration.old_secret = "old_secret"
      body = '{"foo":"anything"}'
      set_rfc9421_headers(body, "old_secret", label: "shopify-webhook-2")
      sig_input_2 = @request.headers["HTTP_SIGNATURE_INPUT"]
      sig_2 = @request.headers["HTTP_SIGNATURE"]

      set_rfc9421_headers(body, "unknown_new_secret", label: "shopify-webhook")
      @request.headers["HTTP_SIGNATURE_INPUT"] = "#{@request.headers["HTTP_SIGNATURE_INPUT"]}, #{sig_input_2}"
      @request.headers["HTTP_SIGNATURE"] = "#{@request.headers["HTTP_SIGNATURE"]}, #{sig_2}"

      post :webhook_action, body: body
      assert_response :ok
    end
  end

  test "rfc9421 rejects tampered shop-domain and webhook-id headers" do
    with_application_test_routes do
      body = '{"foo":"anything"}'

      set_rfc9421_headers(body, "secret")
      @request.headers["HTTP_X_SHOPIFY_SHOP_DOMAIN"] = "evil.myshopify.com"
      post :webhook_action, body: body
      assert_response :unauthorized

      set_rfc9421_headers(body, "secret")
      @request.headers["HTTP_X_SHOPIFY_WEBHOOK_ID"] = "tampered-webhook-id"
      post :webhook_action, body: body
      assert_response :unauthorized
    end
  end

  test "rfc9421 valid signature with non-json body returns bad request" do
    with_application_test_routes do
      post_rfc9421_signed("not json", "secret")
      assert_response :bad_request
    end
  end

  private

  def set_rfc9421_headers(
    body,
    secret,
    use_new_headers: false,
    key_id: "test_api_key",
    created: Time.now.to_i,
    expires: nil,
    label: "shopify-webhook"
  )
    prefix = use_new_headers ? "shopify" : "x-shopify"
    rack_headers = build_rfc9421_webhook_headers(
      body: body,
      use_new_headers: use_new_headers,
      secret: secret,
      key_id: key_id,
      created: created,
      expires: expires,
      label: label,
      headers: {
        "#{prefix}-topic" => "orders/create",
        "#{prefix}-shop-domain" => "snowdevil.myshopify.com",
        "#{prefix}-webhook-id" => "wh-123",
      },
    )
    rack_headers.each { |k, v| @request.headers[k] = v }
  end

  def post_rfc9421_signed(
    body,
    secret,
    use_new_headers: false,
    key_id: "test_api_key",
    created: Time.now.to_i,
    expires: nil,
    action: :webhook_action
  )
    set_rfc9421_headers(
      body,
      secret,
      use_new_headers: use_new_headers,
      key_id: key_id,
      created: created,
      expires: expires,
    )
    post action, body: body
  end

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
