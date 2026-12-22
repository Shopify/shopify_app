# frozen_string_literal: true

module ShopifyApp
  module WebhookVerification
    extend ActiveSupport::Concern
    include ShopifyApp::PayloadVerification

    included do
      skip_before_action :verify_authenticity_token, raise: false
      before_action :verify_request
    end

    private

    def verify_request
      data = request.raw_post
      unless webhook_signature_valid?(data)
        ShopifyApp::Logger.debug("Webhook verification failed - signature invalid")
        return head(:unauthorized)
      end

      unless json_object?(data)
        ShopifyApp::Logger.debug("Webhook verification failed - body is not a JSON object")
        head(:bad_request)
      end
    end

    def webhook_signature_valid?(data)
      secrets = [ShopifyApp.configuration.secret, ShopifyApp.configuration.old_secret].reject(&:blank?)
      expected_key_id = ShopifyApp.configuration.webhook_key_id.presence || ShopifyApp.configuration.api_key.presence
      ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
        raw_body: data,
        headers: request.headers.to_h,
        secrets: secrets,
        expected_key_id: expected_key_id,
      )
    end

    def shop_domain
      shopify_header("shop-domain")
    end
  end
end
