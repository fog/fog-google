require "helpers/test_helper"
require "google/apis/compute_v1"

# Lookups without a zone or region search by name. GCE matches the filter
# value as a regex against the whole field, so the value must be the exact
# name. A leading ".*" would let get("web") return "prod-web".
class UnitTestComputeNameFilters < Minitest::Test
  # Raised by the stubbed list request to stop the lookup once the filter
  # has been captured.
  class FilterCaptured < StandardError; end

  def setup
    Fog.mock!
    @client = Fog::Compute.new(provider: "google",
                               google_project: "foo")
  end

  def teardown
    Fog.unmock!
  end

  def test_servers_get_without_zone_matches_exact_name
    assert_equal("name eq web",
                 filter_sent_to(:list_aggregated_servers) { @client.servers.get("web") })
  end

  def test_instance_group_managers_get_without_zone_matches_exact_name
    assert_equal("name eq web",
                 filter_sent_to(:list_aggregated_instance_group_managers) { @client.instance_group_managers.get("web") })
  end

  def test_disk_types_get_without_zone_matches_exact_name
    assert_equal("name eq pd-ssd",
                 filter_sent_to(:list_aggregated_disk_types) { @client.disk_types.get("pd-ssd") })
  end

  def test_addresses_get_by_name_matches_exact_name
    assert_equal("name eq web",
                 filter_sent_to(:list_aggregated_addresses) { @client.addresses.get_by_name("web") })
  end

  def test_addresses_get_by_ip_address_matches_exact_address
    assert_equal("address eq 10.0.0.1",
                 filter_sent_to(:list_aggregated_addresses) { @client.addresses.get_by_ip_address("10.0.0.1") })
  end

  private

  def filter_sent_to(request, &block)
    filter = nil
    list = lambda do |**opts|
      filter = opts[:filter]
      raise FilterCaptured
    end
    begin
      @client.stub(request, list, &block)
    rescue FilterCaptured
      nil
    end
    filter
  end
end
