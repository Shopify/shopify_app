# frozen_string_literal: true

module ShopifyApp
  module CsrfProtection
    extend ActiveSupport::Concern
    included do
      include ShopifyApp::WithShopifyIdToken
      protect_from_forgery with: :exception, unless: :valid_session_token?
    end

    private

    def valid_session_token?
      # A cross-site form can send an `id_token` param, but it can't set the Authorization header.
      id_token_from_authorization_header.present? && jwt_payload.present?
    end
  end
end
