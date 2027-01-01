# frozen_string_literal: true

require_relative "../../test_helper"

module ShopifyApp
  class ShopDomainUniquenessTest < ActiveSupport::TestCase
    # The mocked stores in the other tests have no table, and this validation needs a real one.
    class DatabaseRecord < ActiveRecord::Base
      self.abstract_class = true
      establish_connection(adapter: "sqlite3", database: ":memory:")

      connection.create_table(:shops) do |t|
        t.string(:shopify_domain, null: false)
        t.string(:shopify_token, null: false)
        t.string(:access_scopes)
      end

      def api_version = ShopifyApp.configuration.api_version
    end

    class Shop < DatabaseRecord
      self.table_name = "shops"
      include ShopifyApp::ShopSessionStorage
    end

    class ShopWithScopes < DatabaseRecord
      self.table_name = "shops"
      include ShopifyApp::ShopSessionStorageWithScopes
    end

    teardown { Shop.delete_all }

    [Shop, ShopWithScopes].each do |model|
      test "#{model.name.demodulize} doesn't check the domain's uniqueness when a save leaves it unchanged" do
        shop = model.create!(shopify_domain: "example.myshopify.com", shopify_token: "old")

        queries = capture_uniqueness_queries { shop.update!(shopify_token: "new") }

        assert_empty queries
        assert_equal "new", shop.reload.shopify_token
      end

      test "#{model.name.demodulize} rejects a new shop whose domain differs only in case" do
        model.create!(shopify_domain: "example.myshopify.com", shopify_token: "token")
        duplicate = model.new(shopify_domain: "EXAMPLE.myshopify.com", shopify_token: "token")

        refute_predicate duplicate, :valid?
        assert duplicate.errors.added?(:shopify_domain, :taken, value: "EXAMPLE.myshopify.com")
      end

      test "#{model.name.demodulize} rejects changing a domain to one that is taken" do
        model.create!(shopify_domain: "example.myshopify.com", shopify_token: "token")
        other = model.create!(shopify_domain: "other.myshopify.com", shopify_token: "token")

        refute other.update(shopify_domain: "Example.myshopify.com")
      end

      test "#{model.name.demodulize} still requires a domain" do
        refute_predicate model.new(shopify_token: "token"), :valid?
      end
    end

    private

    def capture_uniqueness_queries(&block)
      queries = []
      record = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?("LOWER(") }
      ActiveSupport::Notifications.subscribed(record, "sql.active_record", &block)
      queries
    end
  end
end
