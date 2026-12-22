# frozen_string_literal: true

module ShopifyApp
  class ExtensionVerificationController < ActionController::Base
    include ShopifyApp::PayloadVerification
    protect_from_forgery with: :null_session
    before_action :verify_request

    private

    def verify_request
      data = request.raw_post
      unless hmac_valid?(data)
        ShopifyApp::Logger.debug("Extension verification failed due to invalid HMAC")
        return head(:unauthorized)
      end

      unless json_object?(data)
        ShopifyApp::Logger.debug("Extension verification failed - body is not a JSON object")
        head(:bad_request)
      end
    end
  end
end
