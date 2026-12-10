require "helpers/test_helper"
require "google/apis/compute_v1"

class UnitTestDisk < Minitest::Test
  def setup
    Fog.mock!
    @client = Fog::Compute.new(provider: "google",
                               google_project: "foo")
  end

  def teardown
    Fog.unmock!
  end

  def test_new_disk
    disk = Fog::Google::Compute::Disk.new(
      :name => "fog-1",
      :size_gb => 10,
      :zone => "us-central1-a",
      :source_image => "debian-7-wheezy-v20131120"
    )
    assert_equal("fog-1",                     disk.name,         "Fog::Google::Compute::Disk name is incorrect: #{disk.name}")
    assert_equal(10,                          disk.size_gb,      "Fog::Google::Compute::Disk size_gb is incorrect: #{disk.size_gb}")
    assert_equal("us-central1-a",             disk.zone,         "Fog::Google::Compute::Disk zone is incorrect: #{disk.zone}")
    assert_equal("debian-7-wheezy-v20131120", disk.source_image, "Fog::Google::Compute::Disk source_image is incorrect: #{disk.source_image}")
  end

  def test_get_returns_nil_when_disk_is_missing
    not_found = ->(*_) { raise ::Google::Apis::ClientError.new("notFound", status_code: 404) }

    @client.stub(:get_disk, not_found) do
      assert_nil(@client.disks.get("missing", "us-central1-a"))
    end
  end

  def test_reload_clears_status_when_disk_is_gone
    disk = @client.disks.new(:name => "fog-1",
                             :zone => "us-central1-a",
                             :status => "DELETING")
    not_found = ->(*_) { raise ::Google::Apis::ClientError.new("notFound", status_code: 404) }

    @client.stub(:get_disk, not_found) do
      assert_same(disk, disk.reload)
    end
    assert_nil(disk.status)
  end

  def test_reload_returns_nil_on_transmission_error
    disk = @client.disks.new(:name => "fog-1",
                             :zone => "us-central1-a",
                             :status => "READY")
    error = ->(*_) { raise ::Google::Apis::TransmissionError.new("timeout") }

    @client.stub(:get_disk, error) do
      assert_nil(disk.reload)
    end
    assert_equal("READY", disk.status)
  end
end
