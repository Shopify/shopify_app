# frozen_string_literal: true

module ShopifyApp
  module AppProxyVerification
    extend ActiveSupport::Concern

    # Shopify adds each of these to every app proxy request, once.
    APP_PROXY_SHOPIFY_PARAMS = ["logged_in_customer_id", "path_prefix", "shop", "timestamp"].freeze
    APP_PROXY_TIMESTAMP_TOLERANCE = 90 # seconds

    included do
      skip_before_action :verify_authenticity_token, raise: false
      before_action :verify_proxy_request
    end

    def verify_proxy_request
      head(:forbidden) unless query_string_valid?(request.query_string) && shopify_params_match_query?
    end

    private

    # Rails can read the query string differently from Rack::Utils.parse_query, and it also reads params from the
    # request body. The controller must see the same values that were verified for the params that Shopify adds.
    def shopify_params_match_query?
      query_hash = Rack::Utils.parse_query(request.query_string)

      APP_PROXY_SHOPIFY_PARAMS.all? { |name| params[name] == query_hash[name] }
    end

    def query_string_valid?(query_string)
      return false if ShopifyApp.configuration.secret.blank?

      query_hash = Rack::Utils.parse_query(query_string)
      return false unless query_hash.all? { |key, value| [key, *value].compact.all?(&:valid_encoding?) }

      signature = query_hash.delete("signature")
      return false unless signature.is_a?(String)
      return false unless timestamp_within_tolerance?(query_hash["timestamp"])
      return false unless shopify_params_unambiguous?(query_hash)
      return false if shopify_params_shadowed?(query_hash)
      return false unless shopify_param_values_well_formed?(query_hash)

      ActiveSupport::SecurityUtils.secure_compare(
        calculated_signature(query_hash),
        signature,
      )
    end

    def timestamp_within_tolerance?(timestamp)
      return false unless timestamp.is_a?(String) && timestamp.match?(/\A\d+\z/)

      (Time.now.to_i - timestamp.to_i).abs <= APP_PROXY_TIMESTAMP_TOLERANCE
    end

    # The signed string joins the sorted `key=value` pairs with no separator, so it doesn't show where one param
    # ends and the next begins. Sorting puts the params that Shopify adds in the order below, so there must be only
    # one way to find their names in the signed string in that order.
    def shopify_params_unambiguous?(query_hash)
      return false if APP_PROXY_SHOPIFY_PARAMS.any? { |name| query_hash[name].is_a?(Array) }

      signed_string = query_hash.collect { |k, v| "#{k}=#{Array(v).join(",")}" }.sort.join
      names, missing = APP_PROXY_SHOPIFY_PARAMS.partition { |name| query_hash.key?(name) }
      return false if missing.any? { |name| signed_string.include?("#{name}=") }

      # ways[i] counts the ways to find the first i names, in order, in the part of the string scanned so far.
      ways = [1] + [0] * names.size
      signed_string.scan(/(?=(#{Regexp.union(names)})=)/) do |(name)|
        index = names.index(name)
        ways[index + 1] += ways[index]
      end

      ways.last == 1
    end

    # Rails reads a param such as `shop[]` or, on Rack 2, `[shop]` into `params[:shop]`. Rack::Utils.parse_query
    # doesn't, so the check above wouldn't see it.
    def shopify_params_shadowed?(query_hash)
      query_hash.any? do |key, value|
        if APP_PROXY_SHOPIFY_PARAMS.include?(key)
          !value.is_a?(String)
        else
          APP_PROXY_SHOPIFY_PARAMS.include?(key[/\A[\[\]]*([^\[\]]+)/, 1])
        end
      end
    end

    # Shopify sends `shop` as a shop domain, `path_prefix` as a path, and `logged_in_customer_id` as digits or empty.
    def shopify_param_values_well_formed?(query_hash)
      shop = query_hash["shop"]

      shop.is_a?(String) && ShopifyApp::Utils.sanitize_shop_domain(shop) == shop &&
        query_hash["path_prefix"].to_s.start_with?("/") &&
        query_hash["logged_in_customer_id"].to_s.match?(/\A\d*\z/)
    end

    def calculated_signature(query_hash_without_signature)
      sorted_params = query_hash_without_signature.collect { |k, v| "#{k}=#{Array(v).join(",")}" }.sort.join

      OpenSSL::HMAC.hexdigest(
        OpenSSL::Digest.new("sha256"),
        ShopifyApp.configuration.secret,
        sorted_params,
      )
    end
  end
end
