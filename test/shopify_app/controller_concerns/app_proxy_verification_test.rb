# frozen_string_literal: true

require_relative "../../test_helper"

class AppProxyVerificationController < ActionController::Base
  self.allow_forgery_protection = true
  protect_from_forgery with: :exception

  include ShopifyApp::AppProxyVerification

  def basic
    head(:ok)
  end
end

class AppProxyVerificationTest < ActionController::TestCase
  tests AppProxyVerificationController

  SIGNED_AT = 1466106083
  SHOPIFY_PARAMS = {
    "logged_in_customer_id" => "",
    "path_prefix" => "/apps/my-app",
    "shop" => "some-random-store.myshopify.com",
    "timestamp" => SIGNED_AT.to_s,
  }.freeze

  setup do
    ShopifyApp.configure do |config|
      config.secret = "secret"
    end
    travel_to(Time.at(SIGNED_AT))
  end

  test "no_signature" do
    assert_not query_string_valid?("shop=some-random-store.myshopify.com&"\
      "path_prefix=%2Fapps%2Fmy-app&timestamp=1466106083")
  end

  test "basic_query_string" do
    assert query_string_valid?("shop=some-random-store.myshopify.com&path_prefix=%2Fapps%2Fmy-app&timestamp="\
      "1466106083&signature=f5cd7233558b1c50102a6f33c0b63ad1e1072a2fc126cb58d4500f75223cefcd")
    assert_not query_string_valid?("shop=some-random-store.myshopify.com&path_prefix=%2Fapps%2Fmy-app&timestamp="\
      "1466106083&evil=1&signature=f5cd7233558b1c50102a6f33c0b63ad1e1072a2fc126cb58d4500f75223cefcd")
    assert_not query_string_valid?("shop=some-random-store.myshopify.com&path_prefix=%2Fapps%2Fmy-"\
      "app&timestamp=1466106083&evil=1&signature=wrongwrong8b1c50102a6f33c0b63ad1e1072a2fc126cb58d4500f75223cefcd")
  end

  test "query_string_complex_args" do
    assert query_string_valid?("shop=some-random-store.myshopify.com&path_prefix=%2Fapps%2Fmy-app&timestamp"\
      "=1466106083&signature=bbf3aa60e098f08919a2ea4c64a388414f164e6a117a63b03479ac7aa9464b4f&foo=bar&baz[1]"\
      "&baz[2]=b&baz[c[0]]=whatup&baz[c[1]]=notmuch")
    assert query_string_valid?("shop=some-random-store.myshopify.com&path_prefix=%2Fapps%2Fmy-app&"\
      "timestamp=1466106083&foo=bar&baz[1]&baz[2]=b&baz[c[0]]=whatup&baz[c[1]]=notmuch&signature"\
      "=bbf3aa60e098f08919a2ea4c64a388414f164e6a117a63b03479ac7aa9464b4f")
  end

  test "request with invalid signature should fail with 403" do
    with_test_routes do
      invalid_params = {
        shop: "some-random-store.myshopify.com",
        path_prefix: "/apps/my-app",
        timestamp: "1466106083",
        signature: "wrong233558b1c50102a6f33c0b63ad1e1072a2fc126cb58d4500f75223cefcd",
      }
      get :basic, params: invalid_params
      assert_response :forbidden
    end
  end

  test "request with a valid signature should pass" do
    with_test_routes do
      valid_params = {
        shop: "some-random-store.myshopify.com",
        path_prefix: "/apps/my-app",
        timestamp: "1466106083",
        signature: "f5cd7233558b1c50102a6f33c0b63ad1e1072a2fc126cb58d4500f75223cefcd",
      }
      get :basic, params: valid_params
      assert_response :ok
    end
  end

  test "query string signed with an empty secret is invalid when the configured secret is empty" do
    ShopifyApp.configuration.secret = ""

    assert_not query_string_valid?("#{EMPTY_SECRET_QUERY}&signature=#{empty_secret_signature}")
  end

  test "request signed with an empty secret should fail with 403 when the configured secret is empty" do
    ShopifyApp.configuration.secret = ""

    with_test_routes do
      get :basic, params: Rack::Utils.parse_query(EMPTY_SECRET_QUERY).merge(signature: empty_secret_signature)
      assert_response :forbidden
    end
  end

  test "query string with a repeated signature is invalid" do
    signature = shopify_signature(SHOPIFY_PARAMS)

    assert_not query_string_valid?(
      "#{URI.encode_www_form(SHOPIFY_PARAMS)}&signature=#{signature}&signature=#{signature}",
    )
  end

  test "query string with a param name or value that isn't valid UTF-8 is invalid" do
    query_string = URI.encode_www_form(SHOPIFY_PARAMS)

    assert_not query_string_valid?("%FF=1&#{query_string}&signature=abc")
    assert_not query_string_valid?("a=%FF&#{query_string}&signature=abc")
    assert_not query_string_valid?("a=1&a=%FF&#{query_string}&signature=abc")
  end

  test "query string signed more than 90 seconds ago is invalid" do
    query_string = "shop=some-random-store.myshopify.com&path_prefix=%2Fapps%2Fmy-app&timestamp=#{SIGNED_AT}"\
      "&signature=f5cd7233558b1c50102a6f33c0b63ad1e1072a2fc126cb58d4500f75223cefcd"

    travel_to(Time.at(SIGNED_AT + 90))
    assert query_string_valid?(query_string)

    travel_to(Time.at(SIGNED_AT + 91))
    assert_not query_string_valid?(query_string)
  end

  test "query string with a timestamp more than 90 seconds ahead is invalid" do
    query_string = URI.encode_www_form(SHOPIFY_PARAMS.merge("signature" => shopify_signature(SHOPIFY_PARAMS)))

    travel_to(Time.at(SIGNED_AT - 90))
    assert query_string_valid?(query_string)

    travel_to(Time.at(SIGNED_AT - 91))
    assert_not query_string_valid?(query_string)
  end

  test "query string without a timestamp is invalid" do
    params = { "path_prefix" => "/apps/my-app", "shop" => "some-random-store.myshopify.com" }

    assert_not query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
  end

  test "query string with a timestamp that isn't digits is invalid" do
    ["+#{SIGNED_AT}", "#{SIGNED_AT}.0", "#{SIGNED_AT} "].each do |timestamp|
      params = SHOPIFY_PARAMS.merge("timestamp" => timestamp)

      assert_not query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
    end
  end

  test "query string with a shop that isn't a shop domain is invalid" do
    ["some-random-store", "some-random-store.example.com", "some-random-store.myshopify.com/"].each do |shop|
      params = SHOPIFY_PARAMS.merge("shop" => shop)

      assert_not query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
    end
  end

  test "query string without a shop is invalid" do
    params = SHOPIFY_PARAMS.except("shop")

    assert_not query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
  end

  test "query string without a path prefix is invalid" do
    params = SHOPIFY_PARAMS.except("path_prefix")

    assert_not query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
  end

  test "query string with a path prefix that doesn't start with a slash is invalid" do
    params = SHOPIFY_PARAMS.merge("path_prefix" => "apps/my-app")

    assert_not query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
  end

  test "query string that repeats a param Shopify adds is invalid" do
    {
      "logged_in_customer_id" => ["1", "2"],
      "path_prefix" => ["/apps/my-app", "/apps/my-other-app"],
      "shop" => ["some-random-store.myshopify.com", "another-store.myshopify.com"],
      "timestamp" => [SIGNED_AT.to_s, SIGNED_AT.to_s],
    }.each do |name, values|
      params = SHOPIFY_PARAMS.merge(name => values)

      assert_not query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
    end
  end

  test "query string with the params Shopify adds and the app's own params is valid" do
    params = SHOPIFY_PARAMS.merge("page" => "2", "shop_id" => "1", "tags" => ["a", "b"])

    assert query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
  end

  test "query string with app params named after the params Shopify adds is valid" do
    params = SHOPIFY_PARAMS.merge(
      "customer_timestamp" => "1",
      "logged_in_customer_id_shop" => "e",
      "myshop" => "a",
      "workshop" => "b",
      "z_logged_in_customer_id" => "2",
      "z_path_prefix" => "/c",
      "z_shop" => "d",
    )

    assert query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
  end

  test "query string with an app param that could be read as a param Shopify adds is invalid" do
    ["shop_timestamp", "path_prefix_shop", "m_path_prefix"].each do |name|
      params = SHOPIFY_PARAMS.merge(name => "1")

      assert_not query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
    end
  end

  ["shop[]", "shop[a]", "[shop]", "shop]", "[[shop]]", "[shop][a]"].each do |name|
    test "query string with a #{name} param is invalid" do
      params = SHOPIFY_PARAMS.merge(name => "another-store.myshopify.com")

      assert_not query_string_valid?(URI.encode_www_form(params.merge("signature" => shopify_signature(params))))
    end
  end

  test "query string with a param that Shopify adds and no value is invalid" do
    query_string = URI.encode_www_form(SHOPIFY_PARAMS.except("logged_in_customer_id"))
    signature = shopify_signature(SHOPIFY_PARAMS)
    list_signature = shopify_signature(SHOPIFY_PARAMS.merge("logged_in_customer_id[]" => "42"))

    assert_not query_string_valid?("logged_in_customer_id&#{query_string}&signature=#{signature}")
    assert_not query_string_valid?(
      "logged_in_customer_id&logged_in_customer_id[]=42&#{query_string}&signature=#{list_signature}",
    )
  end

  # Each row is the params Shopify signed, then the params of a request that joins to the same signed string.
  {
    "a shop taken from another param's value" => [
      SHOPIFY_PARAMS.merge("r" => "1shop=victim.myshopify.comshopz=", "shop" => "attacker.myshopify.com"),
      SHOPIFY_PARAMS.merge(
        "r" => "1",
        "shop" => "victim.myshopify.com",
        "shopz" => "shop=attacker.myshopify.com",
      ),
    ],
    "a customer ID taken from another param's value" => [
      SHOPIFY_PARAMS.merge("a" => "1logged_in_customer_id=42logged_in_customer_ie="),
      SHOPIFY_PARAMS.merge(
        "a" => "1",
        "logged_in_customer_id" => "42",
        "logged_in_customer_ie" => "logged_in_customer_id=",
      ),
    ],
    "a shop param name split across two params" => [
      SHOPIFY_PARAMS.merge(
        "a" => "1",
        "shop" => "attacker.myshopify.com",
        "shopz" => "shop=victim.myshopify.com",
      ),
      {
        "a" => "1logged_in_customer_i",
        "d" => "pat",
        "h_prefix" => "/apps/my-appsho",
        "p" => "attacker.myshopify.comshopz=",
        "shop" => "victim.myshopify.com",
        "timestamp" => SIGNED_AT.to_s,
      },
    ],
    "a customer ID param name split across two params" => [
      SHOPIFY_PARAMS.merge("a" => "logged_in_customer_", "id" => "42m="),
      SHOPIFY_PARAMS.merge("a" => "", "logged_in_customer_id" => "42", "m" => "l", "ogged_in_customer_id" => ""),
    ],
    "a repeated shop" => [
      SHOPIFY_PARAMS.merge("shop" => "attacker.myshopify.com", "shoq" => ",victim.myshopify.com"),
      SHOPIFY_PARAMS.merge("shop" => ["attacker.myshopify.comshoq=", "victim.myshopify.com"]),
    ],
    "a shop that runs on into the next param" => [
      SHOPIFY_PARAMS.merge("shop" => "attacker.myshopify.com", "shp" => "@victim.myshopify.com"),
      SHOPIFY_PARAMS.merge("shop" => "attacker.myshopify.comshp=@victim.myshopify.com"),
    ],
    "a shop cut short" => [
      SHOPIFY_PARAMS.merge("shop" => "victim-storesz.myshopify.com", "sz" => "1"),
      SHOPIFY_PARAMS.merge("shop" => "victim-store", "sz.myshopify.comsz" => "1"),
    ],
    "a customer ID that runs on into the next param" => [
      SHOPIFY_PARAMS.merge("m" => "42"),
      SHOPIFY_PARAMS.merge("logged_in_customer_id" => "m=42"),
    ],
    "a customer ID param moved into another param's value" => [
      SHOPIFY_PARAMS.merge("a" => "1"),
      SHOPIFY_PARAMS.except("logged_in_customer_id").merge("a" => "1logged_in_customer_id="),
    ],
  }.each do |description, (signed_params, request_params)|
    test "query string with #{description} is invalid" do
      signature = shopify_signature(signed_params)

      assert_not query_string_valid?(URI.encode_www_form(request_params.merge("signature" => signature)))
    end
  end

  test "request with a shop that isn't a shop domain should fail with 403" do
    params = SHOPIFY_PARAMS.merge("shop" => "some-random-store.example.com")

    with_test_routes do
      get :basic, params: params.merge("signature" => shopify_signature(params))
      assert_response :forbidden
    end
  end

  test "request without a path prefix should fail with 403" do
    params = SHOPIFY_PARAMS.except("path_prefix")

    with_test_routes do
      get :basic, params: params.merge("signature" => shopify_signature(params))
      assert_response :forbidden
    end
  end

  test "request with a shop taken from another param's value should fail with 403" do
    signature = shopify_signature(
      SHOPIFY_PARAMS.merge("r" => "1shop=victim.myshopify.comshopz=", "shop" => "attacker.myshopify.com"),
    )

    with_test_routes do
      get :basic, params: SHOPIFY_PARAMS.merge(
        "r" => "1",
        "shop" => "victim.myshopify.com",
        "shopz" => "shop=attacker.myshopify.com",
        "signature" => signature,
      )
      assert_response :forbidden
    end
  end

  test "request with a param Shopify adds only in the body should fail with 403" do
    params = SHOPIFY_PARAMS.except("logged_in_customer_id")
    @request.env["QUERY_STRING"] = URI.encode_www_form(params.merge("signature" => shopify_signature(params)))

    with_test_routes do
      post :basic, params: { logged_in_customer_id: "42" }
      assert_response :forbidden
    end
  end

  test "request with a param Shopify adds in the query and the body should pass" do
    @request.env["QUERY_STRING"] = URI.encode_www_form(
      SHOPIFY_PARAMS.merge("signature" => shopify_signature(SHOPIFY_PARAMS)),
    )

    with_test_routes do
      post :basic, params: { shop: "a form field", note: "hello" }
      assert_response :ok
    end
  end

  private

  EMPTY_SECRET_QUERY = "shop=some-random-store.myshopify.com&path_prefix=%2Fapps%2Fmy-app&timestamp=1466106083"

  def empty_secret_signature
    sorted_params = Rack::Utils.parse_query(EMPTY_SECRET_QUERY).map { |key, value| "#{key}=#{value}" }.sort.join
    OpenSSL::HMAC.hexdigest(OpenSSL::Digest.new("sha256"), "", sorted_params)
  end

  # Signs params the way Shopify signs an app proxy request.
  def shopify_signature(params)
    signed_string = params.map { |key, value| "#{key}=#{Array(value).join(",")}" }.sort.join
    OpenSSL::HMAC.hexdigest(OpenSSL::Digest.new("sha256"), "secret", signed_string)
  end

  def query_string_valid?(query_string)
    AppProxyVerificationController.new.send(:query_string_valid?, query_string)
  end

  def with_test_routes
    with_routing do |set|
      set.draw do
        match "/app_proxy/basic" => "app_proxy_verification#basic", via: [:get, :post]
      end
      yield
    end
  end
end
