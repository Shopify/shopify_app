# frozen_string_literal: true

require_relative "../test_helper"

class ExtensionController < ShopifyApp::ExtensionVerificationController
  def extension_action
    head(:ok)
  end
end

class ExtensionVerificationControllerTest < ActionController::TestCase
  tests ExtensionController

  setup do
    ShopifyApp.configure do |config|
      config.secret = "secret"
      config.old_secret = "old_secret"
    end
  end

  test "return unauthorized when hmac is incorrect" do
    with_application_test_routes do
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] = "invalid_hmac"
      post :extension_action, params: { foo: "anything" }
      assert_response :unauthorized
    end
  end

  test "responds ok when hmac is correct" do
    with_application_test_routes do
      post_signed('{"foo":"anything"}', "HTTP_X_SHOPIFY_HMAC_SHA256")
      assert_response :ok
    end
  end

  test "returns bad request when the signed body is not a JSON object" do
    with_application_test_routes do
      ["foo=anything", "[1]", '"foo"', "not json", "{", ' {"foo":"anything"}'].each do |body|
        post_signed(body, "HTTP_X_SHOPIFY_HMAC_SHA256")
        assert_response :bad_request
      end
    end
  end

  test "return unauthorized when hmac header is missing" do
    with_application_test_routes do
      post :extension_action, params: { foo: "anything" }
      assert_response(:unauthorized)
    end
  end

  test "responds ok when hmac is correct with new header format" do
    with_application_test_routes do
      post_signed('{"foo":"anything"}', "HTTP_SHOPIFY_HMAC_SHA256")
      assert_response :ok
    end
  end

  test "return unauthorized when hmac is incorrect with new header format" do
    with_application_test_routes do
      @request.headers["HTTP_SHOPIFY_HMAC_SHA256"] = "invalid_hmac"
      post :extension_action, params: { foo: "anything" }
      assert_response :unauthorized
    end
  end

  private

  def post_signed(body, header_key)
    @request.headers["CONTENT_TYPE"] = "application/json"
    @request.headers[header_key] = Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", "secret", body))
    post :extension_action, body: body
  end

  def with_application_test_routes
    with_routing do |set|
      set.draw do
        post "/extension_action" => "extension#extension_action"
      end
      yield
    end
  end
end
