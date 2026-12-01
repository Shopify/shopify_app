# frozen_string_literal: true

module ShopifyApp
  class WebhooksManagerJob < ActiveJob::Base
    queue_as do
      ShopifyApp.configuration.webhooks_manager_queue_name
    end

    def perform(shop_domain:, shop_token: nil, **)
      with_shop_session(shop_domain: shop_domain, shop_token: shop_token) do |session|
        WebhooksManager.create_webhooks(session: session)
      end
    end

    private

    def with_shop_session(shop_domain:, shop_token:, &block)
      shop_storage = ShopifyApp::SessionRepository.shop_storage

      if shop_storage.respond_to?(:find_by)
        shop = shop_storage.find_by(shopify_domain: shop_domain)
        if shop.respond_to?(:with_shopify_session)
          return shop.with_shopify_session(&block)
        end
      end

      stored_session = ShopifyApp::SessionRepository.retrieve_shop_session_by_shopify_domain(shop_domain)
      access_token = stored_session&.access_token || shop_token
      return unless access_token

      ShopifyAPI::Auth::Session.temp(shop: shop_domain, access_token: access_token, &block)
    end
  end
end
