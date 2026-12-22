# frozen_string_literal: true

require_relative "../test_helper"
require "shopify_app/test_helpers/webhook_verification_helper"

class OrderUpdateJob < ActiveJob::Base
  include ShopifyAPI::Webhooks::WebhookHandler

  class << self
    def handle(topic:, shop:, body:, webhook_id:, api_version:)
      perform_later(topic: topic, shop_domain: shop, webhook: body)
    end
  end

  def perform; end
end

module ShopifyApp
  class WebhooksControllerTest < ActionDispatch::IntegrationTest
    include ActiveJob::TestHelper
    include ShopifyApp::TestHelpers::WebhookVerificationHelper

    setup do
      WebhooksController.any_instance.stubs(:verify_request).returns(true)
    end

    test "receives webhook and calls process" do
      ShopifyAPI::Webhooks::Registry.stubs(:process).returns(nil)
      ShopifyAPI::Webhooks::Registry.expects(:process).once
      send_webhook "order_update", { foo: :bar }
      assert_response :ok
    end

    test "returns error for webhook with no job class" do
      assert_raises ::ShopifyApp::MissingWebhookJobError do
        ShopifyApp::WebhooksManager.send(:webhook_job_klass, "test")
      end
    end

    test "receives webhook with new header format and calls process" do
      ShopifyAPI::Webhooks::Registry.stubs(:process).returns(nil)
      ShopifyAPI::Webhooks::Registry.expects(:process).once
      send_webhook "order_update", { foo: :bar }, use_new_headers: true
      assert_response :ok
    end

    test "receives webhook with legacy header format and calls process" do
      ShopifyAPI::Webhooks::Registry.stubs(:process).returns(nil)
      ShopifyAPI::Webhooks::Registry.expects(:process).once
      send_webhook "order_update", { foo: :bar }, use_new_headers: false
      assert_response :ok
    end

    test "verifies and processes rfc9421 webhook end to end" do
      WebhooksController.any_instance.unstub(:verify_request)
      ShopifyApp.configure do |config|
        config.api_key = "API_KEY"
        config.secret = "API_SECRET_KEY"
        config.old_secret = nil
        config.webhook_key_id = nil
      end
      ShopifyAPI::Context.setup(
        api_key: "API_KEY",
        api_secret_key: "API_SECRET_KEY",
        api_version: "2024-01",
        host: "https://example.com",
        scope: ["read_products"],
        is_private: false,
        is_embedded: true,
      )
      recorded = register_recording_handler(topic: "orders/updated", path: "webhooks/order_update")

      body = '{"id":1}'
      post(
        shopify_app.webhooks_path("order_update"),
        params: body,
        headers: rfc9421_headers(body: body, topic: "orders/updated", secret: "API_SECRET_KEY", key_id: "API_KEY"),
      )
      assert_response :ok
      assert_equal "orders/updated", recorded.last.topic
      assert_equal "test.myshopify.com", recorded.last.shop
      assert_equal({ "id" => 1 }, recorded.last.body)
    ensure
      ShopifyAPI::Webhooks::Registry.clear
    end

    test "rejects expired rfc9421 webhook with unauthorized end to end" do
      WebhooksController.any_instance.unstub(:verify_request)
      ShopifyApp.configure do |config|
        config.api_key = "API_KEY"
        config.secret = "API_SECRET_KEY"
        config.old_secret = nil
        config.webhook_key_id = nil
      end

      body = '{"id":1}'
      now = Time.now.to_i
      post(
        shopify_app.webhooks_path("order_update"),
        params: body,
        headers: rfc9421_headers(
          body: body,
          topic: "orders/updated",
          secret: "API_SECRET_KEY",
          key_id: "API_KEY",
          created: now - 600,
          expires: now - 300,
        ),
      )
      assert_response :unauthorized
    end

    test "verifies and processes rfc9421 webhook with old_secret and webhook_key_id even if Context is not updated" do
      WebhooksController.any_instance.unstub(:verify_request)
      ShopifyApp.configure do |config|
        config.api_key = "API_KEY"
        config.secret = "NEW_SECRET"
        config.old_secret = "OLD_SECRET"
        config.webhook_key_id = "shop:test.myshopify.com"
      end
      # Intentionally leave Context without old_api_secret_key or webhook_key_id (simulating upgrading app)
      ShopifyAPI::Context.setup(
        api_key: "API_KEY",
        api_secret_key: "NEW_SECRET",
        api_version: "2024-01",
        host: "https://example.com",
        scope: ["read_products"],
        is_private: false,
        is_embedded: true,
      )
      recorded = register_recording_handler(topic: "orders/updated", path: "webhooks/order_update")

      body = '{"id":2}'
      post(
        shopify_app.webhooks_path("order_update"),
        params: body,
        headers: rfc9421_headers(
          body: body,
          topic: "orders/updated",
          secret: "OLD_SECRET",
          key_id: "shop:test.myshopify.com",
        ),
      )
      assert_response :ok
      assert_equal({ "id" => 2 }, recorded.last.body)
    ensure
      ShopifyAPI::Webhooks::Registry.clear
    end

    test "verifies and processes Next-Gen Events rfc9421 webhook with Shopify-* headers and no legacy HMAC" do
      WebhooksController.any_instance.unstub(:verify_request)
      ShopifyApp.configure do |config|
        config.api_key = "API_KEY"
        config.secret = "API_SECRET_KEY"
        config.old_secret = nil
        config.webhook_key_id = nil
      end
      recorded = register_recording_handler(topic: "Product", path: "webhooks/product_events")

      body = '{"topic":"Product","action":"update"}'
      post(
        shopify_app.webhooks_path("product_events"),
        params: body,
        headers: rfc9421_headers(
          body: body,
          topic: "Product",
          secret: "API_SECRET_KEY",
          key_id: "API_KEY",
          use_new_headers: true,
        ),
      )
      assert_response :ok
      assert_equal("Product", recorded.last.topic)
      assert_equal("test.myshopify.com", recorded.last.shop)
    ensure
      ShopifyAPI::Webhooks::Registry.clear
    end

    private

    def register_recording_handler(topic:, path:)
      recorded = []
      handler = Class.new do
        include ShopifyAPI::Webhooks::WebhookHandler

        define_method(:handle) { |data:| recorded << data }
      end.new
      ShopifyAPI::Webhooks::Registry.add_registration(
        topic: topic,
        delivery_method: :http,
        path: path,
        handler: handler,
      )
      recorded
    end

    def rfc9421_headers(body:, topic:, secret:, key_id:, created: Time.now.to_i, expires: nil, use_new_headers: false)
      prefix = use_new_headers ? "shopify" : "x-shopify"
      build_rfc9421_webhook_headers(
        body: body,
        use_new_headers: use_new_headers,
        secret: secret,
        key_id: key_id,
        created: created,
        expires: expires,
        headers: {
          "#{prefix}-topic" => topic,
          "#{prefix}-shop-domain" => "test.myshopify.com",
          "#{prefix}-webhook-id" => "wh-integration-1",
          "#{prefix}-api-version" => "2024-01",
        },
      )
    end

    def send_webhook(name, data, use_new_headers: false)
      post(
        shopify_app.webhooks_path(name),
        params: data,
        headers: headers(name, use_new_headers: use_new_headers),
      )
    end

    def headers(name, use_new_headers: false)
      hmac = OpenSSL::HMAC.digest(
        OpenSSL::Digest.new("sha256"),
        "API_SECRET_KEY",
        "{}",
      )
      if use_new_headers
        {
          "shopify-topic" => name,
          "shopify-hmac-sha256" => Base64.encode64(hmac),
          "shopify-shop-domain" => "test.myshopify.com",
        }
      else
        {
          "x-shopify-topic" => name,
          "x-shopify-hmac-sha256" => Base64.encode64(hmac),
          "x-shopify-shop-domain" => "test.myshopify.com",
        }
      end
    end
  end
end
