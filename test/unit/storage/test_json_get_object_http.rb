require "helpers/test_helper"
require "webmock"

# Requiring webmock turns it on for every test, so keep it off outside this file
WebMock.disable!

# Sends a real google-apis-core download through a stubbed HTTP layer. The
# other get_object tests stub StorageService#get_object, so they can't tell if
# the client stops returning the HTTP response next to the content.
class UnitTestStorageJSONGetObjectHTTP < Minitest::Test
  include WebMock::API

  BODY = "\x00binary body".b.freeze
  GENERATION = 1_520_271_655_416_517
  OBJECT_URL = "https://storage.googleapis.com/storage/v1/b/bucket/o/object".freeze

  def setup
    Fog.unmock!
    WebMock.enable!
    # A ready-made token, so that no test depends on a token request
    @client = Fog::Storage.new(provider: "google", google_project: "test-project",
                               google_auth: "token")
    @download = stub_download
    @metadata = stub_metadata
  end

  def teardown
    WebMock.reset!
    WebMock.disable!
    Fog.mock!
  end

  def test_files_get_reads_the_attributes_from_the_download_response
    file = files.get("object")

    assert_equal(BODY, file.body)
    assert_equal("text/csv", file.content_type)
    assert_equal("CMXl7p/d1dkCEAE=", file.etag)
    assert_equal(GENERATION, file.generation)
    assert_equal(2, file.metageneration)
    assert_equal("STANDARD", file.storage_class)
    assert_equal(BODY.bytesize, file.content_length)
    assert_equal("29h9zQ==", file.crc32c)
    assert_equal("E3lXMfORe5m4VnthJ2ox7g==", file.content_md5)
    assert_requested(@download, times: 1)
    assert_not_requested(@metadata)
  end

  def test_files_get_loads_the_rest_for_the_downloaded_generation
    file = files.get("object")

    assert_equal("private, max-age=60", file.cache_control)
    assert_equal({ color: "blue" }, file.metadata)
    assert_requested(@download, times: 1)
    assert_requested(@metadata, times: 1)
  end

  def test_on_demand_load_stops_if_the_metadata_changed_after_the_download
    changed = stub_request(:get, OBJECT_URL)
              .with(query: hash_including("generation" => GENERATION.to_s, "ifMetagenerationMatch" => "2"))
              .to_return(status: 412)

    file = files.get("object")

    assert_equal(2, file.metageneration)
    assert_nil(file.metadata)
    assert_nil(file.cache_control)
    assert_raises(Fog::Errors::NotFound) { file.save }
    assert_requested(changed, times: 1)
  end

  def test_get_object_metadata_sends_the_preconditions
    conditions = { "ifGenerationMatch" => "5", "ifGenerationNotMatch" => "6",
                   "ifMetagenerationMatch" => "7", "ifMetagenerationNotMatch" => "8" }
    request = stub_request(:get, OBJECT_URL).with(query: hash_including(conditions)).to_return(
      headers: { "Content-Type" => "application/json" }, body: { name: "object" }.to_json
    )

    @client.get_object_metadata("bucket", "object",
                                :if_generation_match => 5, :if_generation_not_match => 6,
                                :if_metageneration_match => 7, :if_metageneration_not_match => 8)

    assert_requested(request, times: 1)
  end

  def test_ranged_get_reads_missing_checksums_from_the_resource
    stub_request(:get, OBJECT_URL)
      .with(query: hash_including("alt" => "media"), headers: { "Range" => "bytes=0-2" })
      .to_return(status: 206, body: BODY.byteslice(0, 3), headers: {
                   "Content-Range" => "bytes 0-2/#{BODY.bytesize}",
                   "X-Goog-Generation" => GENERATION.to_s
                 })
    resource = stub_request(:get, OBJECT_URL).with(query: hash_including("generation" => GENERATION.to_s)).to_return(
      headers: { "Content-Type" => "application/json" },
      body: { md5Hash: "E3lXMfORe5m4VnthJ2ox7g==", crc32c: "29h9zQ==" }.to_json
    )

    file = files.get("object", header: { "Range" => "bytes=0-2" })

    assert_equal(BODY.byteslice(0, 3), file.body)
    assert_not_requested(resource)
    assert_equal("E3lXMfORe5m4VnthJ2ox7g==", file.content_md5)
    assert_equal("29h9zQ==", file.crc32c)
    assert_requested(resource, times: 1)
  end

  def test_reload_then_save_writes_the_replacement
    replacement = "replacement bytes"
    replaced = (GENERATION + 1).to_s
    downloads = stub_request(:get, OBJECT_URL).with(query: hash_including("alt" => "media"))
    downloads.to_return(body: BODY, headers: { "X-Goog-Generation" => GENERATION.to_s })
    downloads.to_return(body: replacement, headers: { "X-Goog-Generation" => replaced })
    stub_request(:get, OBJECT_URL).with(query: hash_including("generation" => GENERATION.to_s)).to_return(status: 404)
    stub_request(:get, OBJECT_URL).with(query: hash_including("generation" => replaced)).to_return(
      headers: { "Content-Type" => "application/json" },
      body: { name: "object", generation: replaced, metadata: { color: "red" } }.to_json
    )

    file = files.get("object")

    assert_raises(Fog::Errors::NotFound) { file.save }
    assert_same(file, file.reload)
    assert_equal(replaced.to_i, file.generation)

    uploaded = []
    put_object = ->(_bucket, _key, body, **options) { uploaded << [body, options[:metadata]] }
    @client.stub(:put_object, put_object) { file.save }

    assert_equal([[replacement, { color: "red" }]], uploaded)
  end

  def test_on_demand_load_sends_the_downloaded_version_without_the_preconditions
    stub_request(:get, OBJECT_URL)
      .with(query: { "alt" => "media", "ifMetagenerationNotMatch" => "1" })
      .to_return(body: BODY, headers: {
                   "X-Goog-Generation" => GENERATION.to_s,
                   "X-Goog-Metageneration" => "2"
                 })
    exact = { "generation" => GENERATION.to_s, "ifMetagenerationMatch" => "2" }
    stub_request(:get, OBJECT_URL).with(query: exact).to_return(status: 412)
    # GCS ignores the exact match when a passing not-match comes with it
    stub_request(:get, OBJECT_URL).with(query: exact.merge("ifMetagenerationNotMatch" => "1"))
                                  .to_return(headers: { "Content-Type" => "application/json" },
                                             body: { metageneration: "3", metadata: { tag: "new" } }.to_json)

    file = files.get("object", if_metageneration_not_match: 1)

    assert_equal(2, file.metageneration)
    assert_nil(file.metadata)
  end

  def test_on_demand_load_drops_the_if_match_header
    file = files.get("object", header: { "If-Match" => "CMXl7p/d1dkCEAE=", "X-Goog-User-Project" => "billing" })

    assert_equal({ color: "blue" }, file.metadata)
    assert_requested(:get, OBJECT_URL, query: hash_including("alt" => "media"),
                                       headers: { "If-Match" => "CMXl7p/d1dkCEAE=" }, times: 1)
    assert_requested(:get, OBJECT_URL, query: hash_including("ifMetagenerationMatch" => "2"), times: 1) do |request|
      !request.headers.key?("If-Match") && request.headers["X-Goog-User-Project"] == "billing"
    end
  end

  def test_reload_discards_a_staged_public_acl
    file = files.get("object")
    file.public = true
    assert_same(file, file.reload)

    uploaded_acls = []
    put = ->(_bucket, _key, _body, **options) { uploaded_acls << options[:predefined_acl] }
    @client.stub(:put_object, put) { file.save }

    assert_equal([nil], uploaded_acls)
  end

  def test_reload_drops_the_original_if_match_header
    media = { "alt" => "media" }
    old_etag = { "If-Match" => "old-etag" }
    conditional = stub_request(:get, OBJECT_URL).with(query: media, headers: old_etag)
                                                .to_return(body: BODY, headers: { "X-Goog-Generation" => GENERATION.to_s })
                                                .then.to_return(status: 412)
    refreshed = stub_request(:get, OBJECT_URL)
                .with(query: media) { |request| !request.headers.key?("If-Match") }
                .to_return(body: "replacement bytes", headers: { "X-Goog-Generation" => (GENERATION + 1).to_s })

    file = files.get("object", header: old_etag)

    assert_same(file, file.reload)
    assert_equal("replacement bytes", file.body)
    assert_requested(conditional, times: 1)
    assert_requested(refreshed, times: 1)
  end

  private

  def files
    @client.directories.new(key: "bucket").files
  end

  def stub_download
    stub_request(:get, OBJECT_URL).with(query: hash_including("alt" => "media")).to_return(
      body: BODY,
      headers: {
        "Content-Type" => "text/csv",
        "ETag" => "CMXl7p/d1dkCEAE=",
        "X-Goog-Generation" => GENERATION.to_s,
        "X-Goog-Metageneration" => "2",
        "X-Goog-Storage-Class" => "STANDARD",
        "X-Goog-Stored-Content-Length" => BODY.bytesize.to_s,
        "X-Goog-Hash" => ["crc32c=29h9zQ==", "md5=E3lXMfORe5m4VnthJ2ox7g=="]
      }
    )
  end

  def stub_metadata
    version = { "generation" => GENERATION.to_s, "ifMetagenerationMatch" => "2" }
    stub_request(:get, OBJECT_URL).with(query: hash_including(version)).to_return(
      headers: { "Content-Type" => "application/json" },
      body: {
        name: "object", bucket: "bucket", generation: GENERATION.to_s, size: BODY.bytesize.to_s,
        cacheControl: "private, max-age=60", metadata: { color: "blue" }
      }.to_json
    )
  end
end
