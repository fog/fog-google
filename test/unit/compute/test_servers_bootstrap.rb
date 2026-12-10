require "helpers/test_helper"
require "google/apis/compute_v1"

class UnitTestServersBootstrap < Minitest::Test
  def setup
    Fog.mock!
    @client = Fog::Compute.new(provider: "google",
                               google_project: "foo")
  end

  def teardown
    Fog.unmock!
  end

  def test_bootstrap_raises_when_image_family_is_missing
    families = []
    not_found = lambda do |family, _project|
      families << family
      raise ::Google::Apis::ClientError.new("notFound", status_code: 404)
    end

    err = @client.stub(:get_image_from_family, not_found) do
      assert_raises(Fog::Errors::NotFound) { @client.servers.bootstrap }
    end

    assert_match(/debian-13/, err.message)
    assert_equal(["debian-13"], families.uniq)
  end
end
