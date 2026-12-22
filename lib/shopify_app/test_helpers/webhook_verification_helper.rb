# frozen_string_literal: true

module ShopifyApp
  module TestHelpers
    module WebhookVerificationHelper
      def authorized_webhook_verification_headers!(params = {}, use_new_headers: false)
        digest = OpenSSL::Digest.new("sha256")
        secret = ShopifyApp.configuration.secret
        valid_hmac = Base64.encode64(OpenSSL::HMAC.digest(digest, secret, params.to_query)).strip
        header_key = use_new_headers ? "HTTP_SHOPIFY_HMAC_SHA256" : "HTTP_X_SHOPIFY_HMAC_SHA256"
        @request.headers[header_key] = valid_hmac
      end

      def unauthorized_webhook_verification_headers!(use_new_headers: false)
        header_key = use_new_headers ? "HTTP_SHOPIFY_HMAC_SHA256" : "HTTP_X_SHOPIFY_HMAC_SHA256"
        @request.headers[header_key] = "invalid_hmac"
      end

      def build_rfc9421_webhook_headers(
        body:,
        headers: {},
        use_new_headers: false,
        secret: ShopifyApp.configuration.secret,
        key_id: nil,
        created: Time.now.to_i,
        expires: nil,
        label: "shopify-webhook",
        existing_headers: {}
      )
        expires ||= created + 300
        resolved_key_id = key_id ||
          ShopifyApp.configuration.webhook_key_id.presence ||
          ShopifyApp.configuration.api_key.presence ||
          "default"
        escaped_key_id = resolved_key_id.to_s.gsub("\\", "\\\\\\\\").gsub('"', '\\"')

        prefix = use_new_headers ? "shopify" : "x-shopify"
        content_digest = "sha-256=:#{Base64.strict_encode64(OpenSSL::Digest::SHA256.digest(body))}:"
        covered_allowlist = ["content-digest", "content-type"] +
          ShopifyAPI::Webhooks::Rfc9421Validator::SDK_REQUIRED_METADATA_HEADERS

        existing = ShopifyAPI::Webhooks::Rfc9421Validator.normalize_headers(existing_headers)
        normalized = existing.slice(*covered_allowlist)
        normalized["content-type"] ||= "application/json"

        caller_keys = []
        headers.each do |k, v|
          norm_k = k.to_s.downcase.sub(/\Ahttp_/, "").tr("_", "-")
          next if norm_k == "content-digest"

          caller_keys << norm_k
          normalized[norm_k] = v.to_s
        end

        webhook_id_key = "#{prefix}-webhook-id"
        generated_id = !normalized.key?(webhook_id_key)
        normalized[webhook_id_key] ||= "test-webhook-id"
        normalized["content-digest"] = content_digest

        covered_keys = normalized.keys.select { |k| covered_allowlist.include?(k) }
        components = ["content-digest"] + (covered_keys - ["content-digest"]).sort
        sig_params = "(#{components.map { |c| "\"#{c}\"" }.join(" ")});created=#{created};expires=#{expires};" \
          "keyid=\"#{escaped_key_id}\";alg=\"hmac-sha256\";tag=\"shopify-webhook-v1\""
        sig_base = (components.map { |c| "\"#{c}\": #{normalized.fetch(c).strip}" } +
          ["\"@signature-params\": #{sig_params}"]).join("\n")
        sig_b64 = Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", secret, sig_base))

        rack_headers = {}
        normalized.each do |k, v|
          rack_key = k == "content-type" ? "CONTENT_TYPE" : "HTTP_#{k.upcase.tr("-", "_")}"
          rack_headers[rack_key] = v
        end
        rack_headers["HTTP_SIGNATURE_INPUT"] = "#{label}=#{sig_params}"
        rack_headers["HTTP_SIGNATURE"] = "#{label}=:#{sig_b64}:"
        @last_generated_rfc9421_webhook_id_key = if generated_id && !caller_keys.include?(webhook_id_key)
          "HTTP_#{webhook_id_key.upcase.tr("-", "_")}"
        end
        rack_headers
      end

      def authorized_rfc9421_webhook_headers!(
        body:,
        headers: {},
        use_new_headers: false,
        secret: ShopifyApp.configuration.secret,
        key_id: nil,
        created: Time.now.to_i,
        expires: nil,
        label: "shopify-webhook"
      )
        expected_id_header = use_new_headers ? "HTTP_SHOPIFY_WEBHOOK_ID" : "HTTP_X_SHOPIFY_WEBHOOK_ID"
        if defined?(@last_generated_rfc9421_webhook_id_key) &&
            @last_generated_rfc9421_webhook_id_key &&
            @last_generated_rfc9421_webhook_id_key != expected_id_header
          @request.delete_header(@last_generated_rfc9421_webhook_id_key)
          @request.headers.env.delete(@last_generated_rfc9421_webhook_id_key)
        end

        rack_headers = build_rfc9421_webhook_headers(
          body: body,
          headers: headers,
          use_new_headers: use_new_headers,
          secret: secret,
          key_id: key_id,
          created: created,
          expires: expires,
          label: label,
          existing_headers: @request.headers.to_h,
        )
        rack_headers.each { |k, v| @request.headers[k] = v }
      end
    end
  end
end
