require "helpers/test_helper"

class UnitTestImage < Minitest::Test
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
end
