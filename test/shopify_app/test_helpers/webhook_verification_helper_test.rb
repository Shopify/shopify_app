# frozen_string_literal: true

require "test_helper"
require "shopify_app/test_helpers/webhook_verification_helper"

class WebhookVerificationHelperTestController < ActionController::Base
  include ShopifyApp::WebhookVerification

  def receive
    head(:ok)
  end
end

class WebhookVerificationHelperTest < ActionController::TestCase
  include ShopifyApp::TestHelpers::WebhookVerificationHelper

  tests WebhookVerificationHelperTestController

  setup do
    ShopifyAppConfigurer.call
  end

  test "authorized_rfc9421_webhook_headers! signs pre-set @request.headers without returning 401" do
    with_helper_test_routes do
      body = '{"id":1}'
      @request.headers["HTTP_X_SHOPIFY_TOPIC"] = "orders/create"
      @request.headers["HTTP_X_SHOPIFY_SHOP_DOMAIN"] = "snowdevil.myshopify.com"

      authorized_rfc9421_webhook_headers!(body: body)
      post :receive, body: body
      assert_response :ok
    end
  end

  test "authorized_rfc9421_webhook_headers! cleanly switches webhook ID headers in both directions" do
    with_helper_test_routes do
      body = '{"id":1}'
      @request.headers["HTTP_X_SHOPIFY_SHOP_DOMAIN"] = "snowdevil.myshopify.com"

      authorized_rfc9421_webhook_headers!(body: body, use_new_headers: false)
      assert_equal("test-webhook-id", @request.headers["HTTP_X_SHOPIFY_WEBHOOK_ID"])
      assert_nil(@request.headers["HTTP_SHOPIFY_WEBHOOK_ID"])
      post :receive, body: body
      assert_response :ok

      authorized_rfc9421_webhook_headers!(body: body, use_new_headers: true)
      assert_equal("test-webhook-id", @request.headers["HTTP_SHOPIFY_WEBHOOK_ID"])
      assert_nil(@request.headers["HTTP_X_SHOPIFY_WEBHOOK_ID"])
      assert_equal("snowdevil.myshopify.com", @request.headers["HTTP_X_SHOPIFY_SHOP_DOMAIN"])
      post :receive, body: body
      assert_response :ok

      authorized_rfc9421_webhook_headers!(body: body, use_new_headers: false)
      assert_equal("test-webhook-id", @request.headers["HTTP_X_SHOPIFY_WEBHOOK_ID"])
      assert_nil(@request.headers["HTTP_SHOPIFY_WEBHOOK_ID"])
      post :receive, body: body
      assert_response :ok
    end
  end

  test "authorized_rfc9421_webhook_headers! excludes uncovered headers and ignores caller Content-Digest" do
    with_helper_test_routes do
      body = '{"id":1}'
      authorized_rfc9421_webhook_headers!(
        body: body,
        headers: {
          "X-Shopify-Hmac-SHA256" => "legacy-hmac",
          "X-Shopify-Order-Id" => "12345",
          "Content-Digest" => "sha-256=:wrong:",
        },
      )

      sig_input = @request.headers["HTTP_SIGNATURE_INPUT"]
      refute_includes(sig_input, "x-shopify-hmac-sha256")
      refute_includes(sig_input, "x-shopify-order-id")
      refute_equal("sha-256=:wrong:", @request.headers["HTTP_CONTENT_DIGEST"])

      post :receive, body: body
      assert_response :ok
    end
  end

  test "authorized_rfc9421_webhook_headers! escapes quotes and backslashes in key_id" do
    with_helper_test_routes do
      body = '{"id":1}'
      special_key_id = 'shop:"quoted"\\slash'
      ShopifyApp.configuration.webhook_key_id = special_key_id

      authorized_rfc9421_webhook_headers!(body: body, key_id: special_key_id)
      post :receive, body: body
      assert_response :ok
    end
  end

  private

  def with_helper_test_routes
    with_routing do |set|
      set.draw do
        post "/helper_webhook" => "webhook_verification_helper_test#receive"
      end
      yield
    end
  end
end
