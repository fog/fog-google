require "helpers/test_helper"

class UnitTestImage < Minitest::Test
  OPERATION_NAME = "operation-123".freeze

  def setup
    Fog.mock!
    @client = Fog::Compute.new(provider: "google",
                               google_project: "foo")
  end

  def teardown
    Fog.unmock!
  end

  def test_project_comes_from_self_link_when_unset
    image = @client.images.new(
      :name => "centos-7-v20180716",
      :self_link => "https://www.googleapis.com/compute/v1/projects/centos-cloud/global/images/centos-7-v20180716"
    )
    assert_equal("centos-cloud", image.project)
  end

  def test_project_attribute_wins_over_self_link
    image = @client.images.new(
      :name => "my-image",
      :project => "my-project",
      :self_link => "https://www.googleapis.com/compute/v1/projects/other/global/images/my-image"
    )
    assert_equal("my-project", image.project)
  end

  def test_project_is_nil_without_attribute_or_self_link
    assert_nil(@client.images.new(:name => "my-image").project)
  end

  def test_save_raises_when_the_insert_operation_fails
    image = @client.images.new(:name => "fog-image",
                               :raw_disk => { :source => "gs://bucket/disk.tar.gz" })
    insert = ->(*_) { Struct.new(:name).new(OPERATION_NAME) }
    failed_op = {
      :name => OPERATION_NAME,
      :status => "DONE",
      :error => { :errors => [{ :code => "PERMISSION_DENIED",
                                :message => "Required 'read' permission for 'disk.tar.gz'" }] }
    }

    err = @client.stub(:insert_image, insert) do
      @client.stub(:get_global_operation, ->(*_) { failed_op }) do
        assert_raises(Fog::Errors::Error) { image.save }
      end
    end

    assert_equal("Error creating image fog-image. Required 'read' permission for 'disk.tar.gz'", err.message)
  end
end
