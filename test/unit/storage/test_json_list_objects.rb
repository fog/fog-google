require "helpers/test_helper"
require "google/apis/storage_v1"

class UnitTestStorageJSONListObjects < Minitest::Test
  def setup
    Fog.unmock!
    @client = Fog::Storage.new(provider: "google", google_project: "test-project",
                               google_json_key_string: json_key)
  end

  def teardown
    Fog.mock!
  end

  def test_passes_allowed_options_to_the_api
    options = {
      delimiter: "/",
      match_glob: "**/*.txt",
      max_results: 10,
      page_token: "token",
      prefix: "a/",
      projection: "full",
      versions: true
    }

    assert_equal(options, list_objects_options(options))
  end

  def test_drops_unknown_options
    assert_equal({ match_glob: "*.txt" }, list_objects_options(match_glob: "*.txt", unknown: "x"))
  end

  private

  def list_objects_options(options)
    received = nil
    list_objects = lambda do |bucket, **kwargs|
      assert_equal("bucket", bucket)
      received = kwargs
      ::Google::Apis::StorageV1::Objects.new
    end
    @client.storage_json.stub(:list_objects, list_objects) do
      @client.list_objects("bucket", options)
    end
    received
  end

  def json_key
    {
      type: "service_account",
      client_email: "test@test-project.iam.gserviceaccount.com",
      private_key: OpenSSL::PKey::RSA.new(2048).to_pem
    }.to_json
  end
end
