# frozen_string_literal: true

require_relative "../../test_helper"
require "action_controller"
require "action_controller/base"

class WebhookVerificationController < ActionController::Base
  self.allow_forgery_protection = true
  protect_from_forgery with: :exception

  include ShopifyApp::WebhookVerification

  def webhook_action
    head(:ok)
  end
end

class WebhookVerificationTest < ActionController::TestCase
  tests WebhookVerificationController

  setup do
    ShopifyApp.configure do |config|
      config.secret = "secret"
      config.old_secret = "old_secret"
    end
  end

  test "webhook verification doesn't blow up when old_secret is nil" do
    ShopifyApp.configuration.old_secret = nil

    with_application_test_routes do
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] = "invalid_hmac"
      post :webhook_action, params: { foo: "anything" }
      assert_response :unauthorized
    end
  end

  test "authorized requests should be successful" do
    with_application_test_routes do
      post_signed('{"foo":"anything"}', "secret")
      assert_response :ok
    end
  end

  test "authorized request validated with old secret should be successful" do
    with_application_test_routes do
      post_signed('{"foo":"anything"}', "old_secret")
      assert_response :ok
    end
  end

  test "signed request whose body is not a JSON object returns bad request" do
    with_application_test_routes do
      [
        "foo=anything&shop=other.myshopify.com",
        "[1]",
        '"foo"',
        "not json",
        '/*=*/{"shop_domain":"other.myshopify.com"}/*&shop=mine.myshopify.com&~=*/',
      ].each do |body|
        post_signed(body, "secret")
        assert_response :bad_request
      end
    end
  end

  test "un-verified request returns unauthorized" do
    with_application_test_routes do
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] = "invalid_hmac"
      post :webhook_action, params: { foo: anything }
      assert_response :unauthorized
    end
  end

  test "request without an hmac header returns unauthorized" do
    with_application_test_routes do
      post :webhook_action, params: { foo: "anything" }
      assert_response(:unauthorized)
    end
  end

  test "request with a blank hmac header returns unauthorized" do
    with_application_test_routes do
      @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] = ""
      post :webhook_action, params: { foo: "anything" }
      assert_response(:unauthorized)
    end
  end

  private

  def post_signed(body, secret)
    @request.headers["CONTENT_TYPE"] = "application/json"
    @request.headers["HTTP_X_SHOPIFY_HMAC_SHA256"] =
      Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", secret, body))
    post :webhook_action, body: body
  end

  def with_application_test_routes
    with_routing do |set|
      set.draw do
        post "/webhook_action" => "webhook_verification#webhook_action"
      end
      yield
    end
  end
end
