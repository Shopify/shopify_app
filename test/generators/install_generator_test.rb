# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/generators/shopify_app/install/install_generator"

class InstallGeneratorTest < Rails::Generators::TestCase
  tests ShopifyApp::Generators::InstallGenerator
  destination File.expand_path("../tmp", File.dirname(__FILE__))

  setup do
    prepare_destination
    provide_existing_gemfile
    provide_existing_application_file
    provide_existing_routes_file
    provide_existing_application_controller
    provide_development_config_file
  end

  test "creates the ShopifyApp initializer" do
    run_generator
    assert_file "config/initializers/shopify_app.rb" do |shopify_app|
      assert_match 'config.application_name = "My Shopify App"', shopify_app
      assert_match "config.api_key = ENV.fetch('SHOPIFY_API_KEY', '')", shopify_app
      assert_match "config.secret = ENV.fetch('SHOPIFY_API_SECRET', '')", shopify_app
      assert_match 'config.scope = "read_products"', shopify_app
      assert_match "config.embedded_app = true", shopify_app
      assert_match "config.new_embedded_auth_strategy = true", shopify_app
      assert_match "config.api_version = \"#{TEST_API_VERSION}\"", shopify_app
      assert_match "config.after_authenticate_job = false", shopify_app

      context_setup = <<~CONTEXT_SETUP
        ShopifyAPI::Context.setup(
              api_key: ShopifyApp.configuration.api_key,
              api_secret_key: ShopifyApp.configuration.secret,
              api_version: ShopifyApp.configuration.api_version,
              host: ENV['HOST'],
              scope: ShopifyApp.configuration.scope,
              is_private: !ENV.fetch('SHOPIFY_APP_PRIVATE_SHOP', '').empty?,
              is_embedded: ShopifyApp.configuration.embedded_app,
              log_level: :info,
              logger: Rails.logger,
              private_shop: ENV.fetch('SHOPIFY_APP_PRIVATE_SHOP', nil),
              user_agent_prefix: "ShopifyApp/\#{ShopifyApp::VERSION}"
            )
      CONTEXT_SETUP

      assert_match context_setup, shopify_app
      assert_match "ShopifyApp::WebhooksManager.add_registrations", shopify_app
    end
  end

  test "creates the ShopifyApp initializer with args" do
    run_generator [
      "--application_name",
      "Test",
      "Name",
      "--api_version",
      "unstable",
      "--scope",
      "read_orders",
      "write_products",
    ]
    assert_file "config/initializers/shopify_app.rb" do |shopify_app|
      assert_match 'config.application_name = "Test Name"', shopify_app
      assert_match "config.api_key = ENV.fetch('SHOPIFY_API_KEY', '')", shopify_app
      assert_match "config.secret = ENV.fetch('SHOPIFY_API_SECRET', '')", shopify_app
      assert_match 'config.scope = "read_orders write_products"', shopify_app
      assert_match "config.embedded_app = true", shopify_app
      assert_match "config.new_embedded_auth_strategy = true", shopify_app
      assert_match 'config.api_version = "unstable"', shopify_app
      assert_match "config.shop_session_repository = 'Shop'", shopify_app
    end
  end

  test "creates the ShopifyApp initializer with double-quoted args" do
    run_generator ["--application_name", "Test", "Name", "--scope", "read_orders", "write_products"]
    assert_file "config/initializers/shopify_app.rb" do |shopify_app|
      assert_match 'config.application_name = "Test Name"', shopify_app
      assert_match "config.api_key = ENV.fetch('SHOPIFY_API_KEY', '')", shopify_app
      assert_match "config.secret = ENV.fetch('SHOPIFY_API_SECRET', '')", shopify_app
      assert_match 'config.scope = "read_orders write_products"', shopify_app
      assert_match "config.embedded_app = true", shopify_app
      assert_match "config.new_embedded_auth_strategy = true", shopify_app
      assert_match "config.shop_session_repository = 'Shop'", shopify_app
    end
  end

  test "creates the ShopifyApp initializer for non embedded app" do
    run_generator ["--embedded", "false"]
    assert_file "config/initializers/shopify_app.rb" do |shopify_app|
      assert_match "config.embedded_app = false", shopify_app
      assert_match "config.new_embedded_auth_strategy = false", shopify_app
    end
  end

  test "creates the embedded_app layout" do
    run_generator
    assert_file "app/views/layouts/embedded_app.html.erb"
    assert_file "app/views/layouts/_flash_messages.html.erb"
  end

  test "adds engine to routes" do
    run_generator
    assert_file "config/routes.rb" do |routes|
      assert_match "mount ShopifyApp::Engine, at: '/'", routes
    end
  end

  test "adds host config to development.rb" do
    run_generator
    assert_file "config/environments/development.rb" do |config|
      assert_match "Allow ngrok tunnels for secure Shopify OAuth redirects\n", config
      assert_match "config.hosts = (config.hosts rescue []) << /[-\\w]+\\.ngrok\\.io/\n", config
      assert_match "Allow Cloudflare tunnels for secure Shopify OAuth redirects\n", config
      assert_match "config.hosts = (config.hosts rescue []) << /(?:[-\\w]+\\.)+trycloudflare\\.com/\n", config
    end
  end

  test "Cloudflare host regex allows trycloudflare.com subdomains" do
    regex_source = ShopifyApp::Generators::InstallGenerator::CLOUDFLARE_HOST
    pattern = Regexp.new(regex_source.delete_prefix("/").delete_suffix("/"))
    permissions = ActionDispatch::HostAuthorization::Permissions.new([pattern])

    assert permissions.allows?("some-random-words.trycloudflare.com")
    assert permissions.allows?("some-random-words.z1.trycloudflare.com")
    assert permissions.allows?("some-random-words.new.trycloudflare.com")
    assert permissions.allows?("a.b.c.trycloudflare.com")
    assert permissions.allows?("some-random-words.z1.trycloudflare.com:3000")

    refute permissions.allows?("trycloudflare.com")
    refute permissions.allows?(".trycloudflare.com")
    refute permissions.allows?("some-random-words..trycloudflare.com")
    refute permissions.allows?("evil-trycloudflare.com")
    refute permissions.allows?("some-random-words.trycloudflare.com.evil.com")
  end
end
