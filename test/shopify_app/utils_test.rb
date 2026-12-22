# frozen_string_literal: true

require_relative "../test_helper"

class UtilsTest < ActiveSupport::TestCase
  setup do
    ShopifyApp.configuration.stubs(:myshopify_domain).returns("myshopify.com")
  end

  [
    "my-shop",
    "my-shop.myshopify.com",
    "https://my-shop.myshopify.com",
    "http://my-shop.myshopify.com",
    "my-shop.shop.dev",
    "https://my-shop.shop.dev",
    "http://my-shop.shop.dev",
  ].each do |good_url|
    test "sanitize_shop_domain for (#{good_url})" do
      assert ShopifyApp::Utils.sanitize_shop_domain(good_url)
    end
  end

  [
    "my-shop",
    "my-shop.myshopify.io",
    "http-shop-from-qa-hell.myshopify.com",
    "https://my-shop.myshopify.io",
    "http://my-shop.myshopify.io",
  ].each do |good_url|
    test "sanitize_shop_domain URL (#{good_url}) with custom myshopify_domain" do
      ShopifyApp.configuration.myshopify_domain = "myshopify.io"
      assert ShopifyApp::Utils.sanitize_shop_domain(good_url)
    end
  end

  test "sanitize_shop_domain URL shopify spin.dev custom myshopify_domain" do
    myshop_domain = "http://shopify.foobar-part-onboard-0d6x.asdf-rygus.us.spin.dev"
    ShopifyApp.configuration.stubs(:myshopify_domain).returns(myshop_domain)
    unified_admin_url = myshop_domain + "/store/shop1/apps/cool_app_hansel"

    assert ShopifyApp::Utils.sanitize_shop_domain(unified_admin_url)
  end

  test "sanitize_shop_domain for url with uppercase characters" do
    assert ShopifyApp::Utils.sanitize_shop_domain("MY-shop.myshopify.com")
  end

  test "unified admin is still trusted as a sanitzed domain" do
    ShopifyApp.configuration.stubs(:myshpoify_domain).returns("totally.cool.domain.com")
    assert ShopifyApp::Utils.sanitize_shop_domain("admin.shopify.com/some_shoppe_over_the_rainbow")
    assert ShopifyApp::Utils.sanitize_shop_domain("some-shoppe-over-the-rainbow.myshopify.com")
    assert ShopifyApp::Utils.sanitize_shop_domain("some-shoppe-over-the-rainbow.myshopify.io")
  end

  test "convert unified admin to old domain" do
    trailing_forward_slash_url = "https://admin.shopify.com/store/store-name/"
    unified_admin_url = "https://admin.shopify.com/store/store-name"

    expected = "store-name.myshopify.com"

    assert_equal expected, ShopifyApp::Utils.sanitize_shop_domain(trailing_forward_slash_url)
    assert_equal expected, ShopifyApp::Utils.sanitize_shop_domain(unified_admin_url)
  end

  [
    "admin.shopify.com/store/e1h07\fff",
    "admin.shopify.com/store/e1h06\vvt",
    "https://admin.shopify.com/store/shop\r\nname",
    "admin.shopify.com/store/evil.com",
    "admin.shopify.com/store/shop name",
  ].each do |bad_url|
    test "sanitize_shop_domain rejects a unified admin URL with an invalid store handle (#{bad_url.inspect})" do
      assert_nil ShopifyApp::Utils.sanitize_shop_domain(bad_url)
    end
  end

  [
    "myshop.com",
    "myshopify.com",
    "shopify.com",
    "two words",
    "store.myshopify.com.evil.com",
    "/foo/bar",
    "foo.myshopify.io.evil.ru",
    "javascript:alert(1)",
  ].each do |bad_url|
    test "sanitize_shop_domain for a non-myshopify URL (#{bad_url})" do
      assert_nil ShopifyApp::Utils.sanitize_shop_domain(bad_url)
    end
  end

  [
    "attacker.example;.myshopify.com",
    "https://attacker.example;.myshopify.com",
    "attacker.example,.myshopify.com",
    "*.myshopify.com",
    "my'shop.myshopify.com",
    "my-shop..myshopify.com",
  ].each do |bad_url|
    test "sanitize_shop_domain rejects a host with characters that aren't valid in a hostname (#{bad_url})" do
      assert_nil ShopifyApp::Utils.sanitize_shop_domain(bad_url)
    end
  end

  test "sanitize_shop_domain keeps underscores and hyphens in a shop domain" do
    assert_equal "my_shop-1.myshopify.com", ShopifyApp::Utils.sanitize_shop_domain("my_shop-1.myshopify.com")
  end

  [1234, true, false, nil, ["store.myshopify.com"], { shop: "store.myshopify.com" }].each do |bad_value|
    test "sanitize_shop_domain rejects a non-String value (#{bad_value.inspect})" do
      assert_nil ShopifyApp::Utils.sanitize_shop_domain(bad_value)
    end
  end

  test "#unified_admin_path returns the path to shop" do
    expected = "https://admin.shopify.com/store/my-shop"
    assert_equal expected, ShopifyApp::Utils.unified_admin_path("my-shop")
  end

  test "#unified_admin_path returns the path to shop with spin env" do
    ENV["SPIN_FQDN"] = "my.spin.dev"
    expected = "https://admin.web.my.spin.dev/store/my-shop"
    assert_equal expected, ShopifyApp::Utils.unified_admin_path("my-shop")
    ENV["SPIN_FQDN"] = nil
  end
end
