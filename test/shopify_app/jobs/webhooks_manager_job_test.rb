# frozen_string_literal: true

require_relative "../../test_helper"

module ShopifyApp
  class WebhooksManagerJobTest < ActiveSupport::TestCase
    test "#perform uses shop.with_shopify_session when shop_storage returns a shop with with_shopify_session" do
      shop_domain = "example.myshopify.com"
      refreshed_session = ShopifyAPI::Auth::Session.new(shop: shop_domain, access_token: "refreshed-token")

      shop = mock("shop")
      shop.expects(:with_shopify_session).yields(refreshed_session)

      shop_storage = Class.new do
        class << self
          attr_accessor :shop_record

          def store(*); end
          def retrieve(*); end
          def retrieve_by_shopify_domain(*); end

          def find_by(shopify_domain:)
            shop_record if shopify_domain == "example.myshopify.com"
          end
        end
      end
      shop_storage.shop_record = shop

      ShopifyApp::SessionRepository.shop_storage = shop_storage

      ShopifyApp::WebhooksManager.expects(:create_webhooks).with do |session:|
        session.shop == shop_domain && session.access_token == "refreshed-token"
      end.once

      ShopifyApp::WebhooksManagerJob.perform_now(shop_domain: shop_domain, shop_token: "stale-token")
    end

    test "#perform uses the stored session token instead of a stale shop_token" do
      shop_domain = "example.myshopify.com"
      ShopifyApp::SessionRepository.shop_storage = ShopifyApp::InMemoryShopSessionStore
      ShopifyApp::SessionRepository.store_shop_session(
        ShopifyAPI::Auth::Session.new(shop: shop_domain, access_token: "refreshed-token"),
      )

      ShopifyApp::WebhooksManager.expects(:create_webhooks).with do |session:|
        session.shop == shop_domain && session.access_token == "refreshed-token"
      end.once

      ShopifyApp::WebhooksManagerJob.perform_now(shop_domain: shop_domain, shop_token: "stale-token")
    end

    test "#perform works without shop_token when shop session is stored" do
      shop_domain = "example.myshopify.com"
      ShopifyApp::SessionRepository.shop_storage = ShopifyApp::InMemoryShopSessionStore
      ShopifyApp::SessionRepository.store_shop_session(
        ShopifyAPI::Auth::Session.new(shop: shop_domain, access_token: "refreshed-token"),
      )

      ShopifyApp::WebhooksManager.expects(:create_webhooks).with do |session:|
        session.shop == shop_domain && session.access_token == "refreshed-token"
      end.once

      ShopifyApp::WebhooksManagerJob.perform_now(shop_domain: shop_domain)
    end

    test "#perform falls back to shop_token when shop is not found in storage" do
      shop_domain = "unknown.myshopify.com"
      ShopifyApp::SessionRepository.shop_storage = ShopifyApp::InMemoryShopSessionStore

      ShopifyApp::WebhooksManager.expects(:create_webhooks).with do |session:|
        session.shop == shop_domain && session.access_token == "fallback-token"
      end.once

      ShopifyApp::WebhooksManagerJob.perform_now(shop_domain: shop_domain, shop_token: "fallback-token")
    end
  end
end
