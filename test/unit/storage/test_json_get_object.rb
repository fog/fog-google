require "helpers/test_helper"
require "google/apis/storage_v1"

class UnitTestStorageJSONGetObject < Minitest::Test
  BODY = "\x00binary body".b.freeze

  UPDATED = Time.utc(2026, 12, 1, 12).freeze

  HEADERS = {
    "content-type" => "text/csv",
    "etag" => "CMXl7p/d1dkCEAE=",
    "x-goog-generation" => "1520271655416517",
    "x-goog-metageneration" => "2",
    "x-goog-storage-class" => "STANDARD",
    "x-goog-stored-content-length" => BODY.bytesize.to_s,
    "x-goog-hash" => "crc32c=29h9zQ==,md5=E3lXMfORe5m4VnthJ2ox7g=="
  }.freeze

  # google-apis-core 1.x returns a Faraday response, whose header values are Strings
  FaradayResponse = Struct.new(:header)

  # google-apis-core 0.x returns an HTTP::Message, whose header values are Arrays
  # and which repeats a header instead of joining its values
  class HttpclientResponse
    def header
      headers = HEADERS.map { |name, value| [name, [value]] }.to_h
      headers["x-goog-hash"] = HEADERS["x-goog-hash"].split(",")
      headers
    end
  end

  def setup
    Fog.unmock!
    @client = Fog::Storage.new(provider: "google", google_project: "test-project",
                               google_json_key_string: json_key)
    @requests = []
    @metadata_generations = []
    @metadata_projections = []
    @metadata_names = []
    @metadata_metagenerations = []
    @metadata_error = nil
    @download_error = nil
    @download_options = []
    @download_body = BODY
    @response = FaradayResponse.new(HEADERS)
  end

  def teardown
    Fog.mock!
  end

  def test_get_object_fetches_the_metadata_by_default
    object = stub_storage { @client.get_object("bucket", "object") }

    assert_equal(%i(metadata download), @requests)
    assert_equal(BODY, object[:body])
    assert_equal("https://example.com/object", object[:self_link])
  end

  def test_get_object_without_metadata_only_downloads
    object = stub_storage { @client.get_object("bucket", "object", fetch_metadata: false) }

    assert_equal(%i(download), @requests)
    assert_equal(expected_download_object, object)
  end

  def test_get_object_without_metadata_reads_repeated_array_headers
    @response = HttpclientResponse.new

    object = stub_storage { @client.get_object("bucket", "object", fetch_metadata: false) }

    assert_equal(expected_download_object, object)
  end

  def test_get_object_without_metadata_leaves_out_missing_headers
    @response = FaradayResponse.new(HEADERS.slice("content-type"))

    object = stub_storage { @client.get_object("bucket", "object", fetch_metadata: false) }

    assert_equal({ name: "object", bucket: "bucket", content_type: "text/csv", body: BODY }, object)
  end

  def test_get_object_without_metadata_yields_the_content_to_a_block
    chunks = []

    object = stub_storage do
      @client.get_object("bucket", "object", fetch_metadata: false) { |chunk, _, _| chunks << chunk }
    end

    assert_equal([BODY], chunks)
    refute(object.key?(:body))
    assert_equal("text/csv", object[:content_type])
  end

  def test_files_get_only_downloads
    file = stub_storage { files.get("object") }

    assert_equal(%i(download), @requests)
    assert_equal("object", file.key)
    assert_equal("text/csv", file.content_type)
    assert_equal(BODY.bytesize, file.content_length)
    assert_equal("E3lXMfORe5m4VnthJ2ox7g==", file.content_md5)
    assert_equal(BODY, file.body)
  end

  def test_attribute_missing_from_the_download_is_read_from_the_resource
    @response = FaradayResponse.new(HEADERS.reject { |name, _| name == "x-goog-stored-content-length" })

    stub_storage do
      file = files.get("object")

      assert_equal("text/csv", file.content_type)
      assert_equal(%i(download), @requests)
      assert_equal(BODY.bytesize, file.content_length)
    end

    assert_equal(%i(download metadata), @requests)
  end

  def test_files_get_loads_the_resource_when_first_read
    stub_storage do
      file = files.get("object")

      assert_equal("https://example.com/object", file.self_link)
      assert_equal({ color: "blue" }, file.metadata)
      assert_equal("private, max-age=60", file.cache_control)
      assert_equal(UPDATED, file.last_modified)
    end

    assert_equal(%i(download metadata), @requests)
    assert_equal([1_520_271_655_416_517], @metadata_generations,
                 "the resource should be loaded for the downloaded generation")
    assert_equal([2], @metadata_metagenerations,
                 "the resource should be loaded for the downloaded metageneration")
  end

  def test_files_get_with_metadata_up_front
    stub_storage do
      file = files.get("object", fetch_metadata: true)

      assert_equal(%i(metadata download), @requests)
      assert_equal("https://example.com/object", file.self_link)
    end

    assert_equal(%i(metadata download), @requests)
  end

  def test_loaded_resource_keeps_attributes_that_are_set
    stub_storage do
      file = files.get("object")
      file.cache_control = "no-store"

      assert_equal({ color: "blue" }, file.metadata)
      assert_equal("no-store", file.cache_control)
      assert_equal("text/csv", file.content_type)
    end
  end

  def test_save_after_get_keeps_the_stored_attributes
    saved = []
    put_object = ->(_bucket, _key, _body, **options) { saved << options }

    stub_storage do
      @client.stub(:put_object, put_object) do
        file = files.get("object")
        file.body = "new body"
        file.save
      end
    end

    assert_equal(%i(download metadata), @requests)
    assert_equal("private, max-age=60", saved.first[:cache_control])
    assert_equal({ color: "blue" }, saved.first[:metadata])
    assert_equal("text/csv", saved.first[:content_type])
  end

  def test_resource_that_is_gone_leaves_the_attributes_empty
    @metadata_error = ::Google::Apis::ClientError.new("notFound", status_code: 404)

    stub_storage do
      file = files.get("object")

      assert_nil(file.self_link)
      assert_nil(file.metadata)
    end

    assert_equal(%i(download metadata), @requests)
  end

  def test_resource_is_loaded_with_the_options_given_to_get
    stub_storage do
      file = files.get("object", projection: "full")

      assert_equal({ entity: "user-1" }, file.owner)
    end

    assert_equal(["full"], @metadata_projections)
    assert_equal([1_520_271_655_416_517], @metadata_generations)
  end

  def test_resource_is_loaded_from_the_downloaded_object
    saved = []
    put_object = ->(_bucket, key, _body, **options) { saved << [key, options] }

    stub_storage do
      @client.stub(:put_object, put_object) do
        file = files.get("object")
        file.key = "copy"
        file.save
      end
    end

    assert_equal(["object"], @metadata_names)
    assert_equal([1_520_271_655_416_517], @metadata_generations)
    assert_equal("copy", saved.first[0])
    assert_equal({ color: "blue" }, saved.first[1][:metadata])
    assert_equal("private, max-age=60", saved.first[1][:cache_control])
  end

  def test_failed_resource_load_is_sent_again
    @metadata_error = ::Google::Apis::ServerError.new("backendError", status_code: 503)

    stub_storage do
      file = files.get("object")

      assert_raises(::Google::Apis::ServerError) { file.metadata }

      @metadata_error = nil

      assert_equal({ color: "blue" }, file.metadata)
    end

    assert_equal(%i(download metadata metadata), @requests)
  end

  def test_save_raises_when_the_resource_is_gone
    @metadata_error = ::Google::Apis::ClientError.new("notFound", status_code: 404)
    saved = []
    put_object = ->(_bucket, _key, _body, **options) { saved << options }

    stub_storage do
      @client.stub(:put_object, put_object) do
        file = files.get("object")
        file.body = "new body"

        assert_nil(file.metadata)
        assert_raises(Fog::Errors::NotFound) { file.save }
      end
    end

    assert_empty(saved)
    assert_equal(%i(download metadata), @requests)
  end

  def test_save_raises_when_the_metadata_changed
    @metadata_error = ::Google::Apis::ClientError.new("conditionNotMet", status_code: 412)
    saved = []
    put_object = ->(_bucket, _key, _body, **options) { saved << options }

    stub_storage do
      @client.stub(:put_object, put_object) do
        file = files.get("object")
        file.body = "new body"

        assert_nil(file.metadata)
        assert_nil(file.cache_control)
        assert_raises(Fog::Errors::NotFound) { file.save }
      end
    end

    assert_empty(saved)
    assert_equal(%i(download metadata), @requests)
  end

  def test_reload_reads_the_object_again
    stub_storage do
      file = files.get("object")
      file.cache_control = "no-store"
      file.body = "an unsaved change"
      @download_body = "replacement"
      @requests.clear

      assert_same(file, file.reload)
      assert_equal(%i(download), @requests)
      assert_equal("replacement", file.body)
      assert_equal("private, max-age=60", file.cache_control)
      assert_equal({ color: "blue" }, file.metadata)
    end

    assert_equal(%i(download metadata), @requests)
    assert_equal([1_520_271_655_416_517], @metadata_generations,
                 "the resource should be loaded for the generation that reload downloaded")
  end

  def test_reload_reuses_the_get_options_without_the_preconditions
    header = { "x-goog-user-project" => "billing-project" }

    stub_storage do
      file = files.get("object", generation: 1_520_271_655_416_517, projection: "full",
                                 if_generation_match: 1_520_271_655_416_517,
                                 if_metageneration_not_match: 1, header: header)
      file.reload
    end

    first, again = @download_options
    assert_equal(1_520_271_655_416_517, again[:generation])
    assert_equal("full", again[:projection])
    assert_equal(header, again[:options].header)
    assert_equal(1_520_271_655_416_517, first[:if_generation_match])
    assert_equal(1, first[:if_metageneration_not_match])
    assert_nil(again[:if_generation_match])
    assert_nil(again[:if_metageneration_not_match])
  end

  def test_reload_keeps_fetch_metadata
    stub_storage do
      file = files.get("object", fetch_metadata: true)
      @requests.clear
      file.reload

      assert_equal(%i(metadata download), @requests)
      assert_equal({ color: "blue" }, file.metadata)
    end

    assert_equal(%i(metadata download), @requests)
  end

  def test_reload_after_save_reads_the_latest_generation
    stub_storage do
      @client.stub(:put_object, ->(*_args, **_options) {}) do
        file = files.get("object", generation: 1_520_271_655_416_517, projection: "full")
        file.body = "new body"
        file.save
        file.reload
      end
    end

    first, again = @download_options
    assert_equal(1_520_271_655_416_517, first[:generation])
    assert_nil(again[:generation], "the saved object has a new generation")
    assert_equal("full", again[:projection])
  end

  def test_copy_is_built_from_the_copy_response
    copied = ::Google::Apis::StorageV1::Object.new(
      name: "copy", bucket: "target", size: BODY.bytesize, content_type: "text/csv",
      generation: 1_520_271_655_416_518, metageneration: 1,
      cache_control: "private, max-age=60", metadata: { "color" => "blue" }
    )
    copies = []
    copy_object = lambda do |*args|
      copies << args
      copied
    end

    copy = nil
    stub_storage do
      @client.stub(:copy_object, copy_object) do
        copy = files.new(key: "object").copy("target", "copy", content_type: "text/csv")
      end
    end

    assert_empty(@requests, "the copy response has the attributes, so nothing is read")
    assert_equal([["bucket", "object", "target", "copy", { content_type: "text/csv" }]], copies)
    assert_equal("target", copy.directory.key)
    assert_equal("copy", copy.key)
    assert_equal(1_520_271_655_416_518, copy.generation)
    assert_equal({ color: "blue" }, copy.metadata)
    assert_equal("private, max-age=60", copy.cache_control)
    assert_equal(BODY, stub_storage { copy.body })
    assert_equal(%i(download), @requests)
  end

  def test_reload_of_a_missing_object_returns_nil
    stub_storage do
      file = files.get("object")
      @download_error = ::Google::Apis::ClientError.new("notFound", status_code: 404)

      assert_nil(file.reload)
      assert_equal(BODY, file.body)
    end
  end

  def test_reload_raises_an_error_other_than_not_found
    stub_storage do
      file = files.get("object")
      @download_error = ::Google::Apis::ClientError.new("forbidden", status_code: 403)

      assert_raises(::Google::Apis::ClientError) { file.reload }
      assert_equal("text/csv", file.content_type)
    end
  end

  def test_save_after_reload_writes_the_replacement
    @metadata_error = ::Google::Apis::ClientError.new("notFound", status_code: 404)
    saved = []
    put_object = ->(_bucket, _key, body, **options) { saved << [body, options] }

    stub_storage do
      @client.stub(:put_object, put_object) do
        file = files.get("object")

        assert_raises(Fog::Errors::NotFound) { file.save }

        @metadata_error = nil
        @download_body = "replacement"
        file.reload
        file.save
      end
    end

    assert_equal(1, saved.size)
    assert_equal("replacement", saved.first[0])
    assert_equal({ color: "blue" }, saved.first[1][:metadata])
    assert_equal("private, max-age=60", saved.first[1][:cache_control])
  end

  def test_inspect_does_not_load_the_resource
    stub_storage do
      file = files.get("object")

      assert_includes(file.inspect, "content_type=\"text/csv\"")
      assert_equal(%i(download), @requests)

      assert_equal("https://example.com/object", file.self_link)
      assert_includes(file.inspect, "https://example.com/object")
    end

    assert_equal(%i(download metadata), @requests)
  end

  def test_new_file_loads_nothing
    stub_storage { assert_nil(files.new(key: "object").metadata) }

    assert_empty(@requests)
  end

  def test_file_body_is_loaded_with_one_request
    body = stub_storage { files.new(key: "object").body }

    assert_equal(%i(download), @requests)
    assert_equal(BODY, body)
  end

  private

  def json_key
    {
      type: "service_account",
      client_email: "test@test-project.iam.gserviceaccount.com",
      private_key: OpenSSL::PKey::RSA.new(2048).to_pem
    }.to_json
  end

  def files
    @client.directories.new(key: "bucket").files
  end

  def expected_download_object
    {
      name: "object",
      bucket: "bucket",
      content_type: "text/csv",
      etag: "CMXl7p/d1dkCEAE=",
      generation: 1_520_271_655_416_517,
      metageneration: 2,
      storage_class: "STANDARD",
      size: BODY.bytesize,
      crc32c: "29h9zQ==",
      md5_hash: "E3lXMfORe5m4VnthJ2ox7g==",
      body: BODY
    }
  end

  # Stands in for Google::Apis::StorageV1::StorageService#get_object, which returns the
  # object resource, or with a download_dest the IO and the HTTP response
  def stub_storage(&block)
    get_object = lambda do |bucket, name, download_dest: nil, generation: nil, projection: nil, **options|
      if download_dest
        @requests << :download
        @download_options << { generation: generation, projection: projection }.merge(options)
        raise @download_error if @download_error

        download_dest.write(@download_body)
        [download_dest, @response]
      else
        @requests << :metadata
        @metadata_generations << generation
        @metadata_projections << projection
        @metadata_names << name
        @metadata_metagenerations << options[:if_metageneration_match]
        raise @metadata_error if @metadata_error

        object = ::Google::Apis::StorageV1::Object.new(name: name, bucket: bucket, size: BODY.bytesize,
                                                       self_link: "https://example.com/object",
                                                       cache_control: "private, max-age=60",
                                                       metadata: { "color" => "blue" }, updated: UPDATED)
        object.owner = ::Google::Apis::StorageV1::Object::Owner.new(entity: "user-1") if projection == "full"
        object
      end
    end

    @client.storage_json.stub(:get_object, get_object, &block)
  end
end
