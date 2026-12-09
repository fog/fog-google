require "helpers/integration_test_helper"
require "integration/storage/storage_shared"
require "securerandom"
require "base64"
require "tempfile"

class TestStorageRequests < StorageShared
  def test_files_create_file
    file_name = new_object_name
    @client.directories.get(some_bucket_name).files.create(
      :key => file_name,
      :body => some_temp_file
    )

    object = @client.get_object(some_bucket_name, file_name)
    assert_equal(object[:body], temp_file_content)
  end

  def test_files_create_string
    expected_body = "A file body"
    file_name = new_object_name
    @client.directories.get(some_bucket_name).files.create(
      :key => file_name,
      :body => expected_body
    )

    object = @client.get_object(some_bucket_name, file_name)
    assert_equal(object[:body], expected_body)
  end

  def test_files_create_predefined_acl
    @client.directories.get(some_bucket_name).files.create(
      :key => new_object_name,
      :body => some_temp_file,
      :predefined_acl => "publicRead"
    )
  end

  def test_files_create_invalid_predefined_acl
    assert_raises(ArgumentError) do
      @client.directories.get(some_bucket_name).files.create(
        :key => new_object_name,
        :body => some_temp_file,
        :predefined_acl => "invalidAcl"
      )
    end
  end

  def test_files_get
    content = @client.directories.get(some_bucket_name).files.get(some_object_name)
    assert_equal(content.body, temp_file_content)
  end

  def test_files_get_loads_metadata_on_demand
    file_name = new_object_name
    directory = @client.directories.get(some_bucket_name)
    directory.files.create(:key => file_name, :body => temp_file_content,
                           :cache_control => "private, max-age=60",
                           :metadata => { "color" => "blue" })

    file = directory.files.get(file_name)

    assert_equal(temp_file_content, file.body)
    assert_equal("private, max-age=60", file.cache_control)
    assert_equal({ :color => "blue" }, file.metadata)
    refute_nil(file.self_link)
  end

  def test_files_get_then_save_keeps_metadata
    file_name = new_object_name
    directory = @client.directories.get(some_bucket_name)
    directory.files.create(:key => file_name, :body => temp_file_content,
                           :cache_control => "private, max-age=60",
                           :metadata => { "color" => "blue" })

    file = directory.files.get(file_name)
    file.body = "A new body"
    file.save

    saved = directory.files.head(file_name)
    assert_equal("private, max-age=60", saved.cache_control)
    assert_equal({ :color => "blue" }, saved.metadata)
  end

  def test_files_get_with_a_not_match_loads_only_the_downloaded_metageneration
    file_name = new_object_name
    directory = @client.directories.get(some_bucket_name)
    directory.files.create(:key => file_name, :body => temp_file_content, :metadata => { "tag" => "old" })

    file = directory.files.get(file_name, :if_metageneration_not_match => 100)
    # Changes the metadata after the download, so the metageneration goes up
    @client.storage_json.patch_object(some_bucket_name, file_name,
                                      ::Google::Apis::StorageV1::Object.new(metadata: { "tag" => "new" }))

    assert_equal(1, file.metageneration)
    assert_nil(file.metadata)
    assert_raises(Fog::Errors::NotFound) { file.save }
    assert_same(file, file.reload)
    assert_equal({ :tag => "new" }, file.metadata)
  end

  def test_files_set_body_string
    file_name = new_object_name
    directory = @client.directories.get(some_bucket_name)
    file = directory.files.create(
      :key => file_name,
      :body => temp_file_content
    )

    assert_equal(file.body, temp_file_content)

    new_body = "Changed file body"
    file.body = new_body
    file.save

    updated_file = directory.files.get(file_name)
    assert_equal(updated_file.body, new_body)
  end

  def test_files_set_body_file
    file_name = new_object_name
    directory = @client.directories.get(some_bucket_name)
    file = directory.files.create(
      :key => file_name,
      :body => some_temp_file
    )

    new_body = "Changed file body"
    file.body = new_body
    file.save

    updated_file = directory.files.get(file_name)
    assert_equal(updated_file.body, new_body)
  end

  def test_files_metadata
    content = @client.directories.get(some_bucket_name).files.metadata(some_object_name)
    assert_equal(content.content_length, temp_file_content.length)
    assert_equal(content.key, some_object_name)
  end

  def test_files_destroy
    file_name = new_object_name
    @client.directories.get(some_bucket_name).files.create(
      :key => file_name,
      :body => some_temp_file
    )

    @client.directories.get(some_bucket_name).files.destroy(file_name)

    assert_nil(@client.directories.get(some_bucket_name).files.get(file_name))
  end

  def test_files_all
    file_name = new_object_name
    @client.directories.get(some_bucket_name).files.create(
      :key => file_name,
      :body => some_temp_file
    )

    result = @client.directories.get(some_bucket_name).files.all
    if result.nil?
      raise StandardError.new("no files found")
    end

    unless result.any? { |file| file.key == file_name  }
      raise StandardError.new("failed to find expected file")
    end
  end

  def test_files_each
    file_name = new_object_name
    @client.directories.get(some_bucket_name).files.create(
      :key => file_name,
      :body => some_temp_file
    )

    found_file = false
    @client.directories.get(some_bucket_name).files.each do |file|
      if file.key == file_name
        found_file = true
      end
    end
    assert_equal(true, found_file, "failed to find expected file while iterating")
  end

  def test_files_each_keeps_options_given_to_all
    directory = @client.directories.get(some_bucket_name)
    # keys on both sides of the prefix, so that losing it would bring them in
    %w(0/1 a/1 a/2 a/3 b/1).each { |key| directory.files.create(:key => key, :body => temp_file_content) }

    keys = []
    directory.files.all(:prefix => "a/", :max_results => 2).each { |file| keys << file.key }
    assert_equal(%w(a/1 a/2 a/3), keys)
  end

  def test_files_all_with_match_glob
    directory = @client.directories.get(some_bucket_name)
    %w(glob/1.txt glob/2.csv glob/sub/3.txt).each do |key|
      directory.files.create(:key => key, :body => temp_file_content)
    end

    keys = directory.files.all(:prefix => "glob/", :match_glob => "glob/*.txt").map(&:key)
    assert_equal(%w(glob/1.txt), keys)

    keys = []
    directory.files.all(:match_glob => "glob/**.txt", :max_results => 1).each { |file| keys << file.key }
    assert_equal(%w(glob/1.txt glob/sub/3.txt), keys)
  end

  def test_files_copy
    target_object_name = new_object_name
    copy = @client.directories.get(some_bucket_name).files.get(some_object_name).copy(some_bucket_name,
                                                                                      target_object_name)
    stored = @client.get_object_metadata(some_bucket_name, target_object_name)

    assert_equal(target_object_name, copy.key)
    assert_equal(some_bucket_name, copy.directory.key)
    assert_equal(stored.generation, copy.generation)
    assert_equal(stored.etag, copy.etag)
    assert_equal(stored.size, copy.content_length)
    assert_equal(temp_file_content, copy.body)

    content = @client.directories.get(some_bucket_name).files.get(target_object_name)
    assert_equal(content.body, temp_file_content)
  end

  def test_files_copy_to_another_bucket_with_options
    source_name = new_object_name
    target_bucket = new_bucket_name
    @client.put_bucket(target_bucket)
    directory = @client.directories.get(some_bucket_name)
    directory.files.create(:key => source_name, :body => temp_file_content,
                           :cache_control => "private, max-age=60",
                           :metadata => { "color" => "blue" })

    copy = directory.files.get(source_name).copy(target_bucket, new_object_name, :content_type => "text/plain")
    stored = @client.get_object_metadata(target_bucket, copy.key).to_h

    assert_equal(target_bucket, copy.directory.key)
    assert_equal("text/plain", copy.content_type)
    %i(content_type cache_control metadata generation metageneration etag crc32c md5_hash size).each do |name|
      assert_equal(stored[name], copy.attributes[Fog::Google::StorageJSON::File.aliases[name] || name],
                   "#{name} should match the stored copy")
    end
    assert_equal(temp_file_content, copy.body)
  end

  def test_files_public_url
    url = @client.directories.get(some_bucket_name).files.get(some_object_name).public_url
    assert_match(/storage.googleapis.com/, url)
  end

  def test_files_get_https_url
    directory = @client.directories.get(some_bucket_name)
    https_url = directory.files.get_https_url("fog-testfile", (Time.now + 60).to_i)
    assert_match(/https/, https_url)
    assert_match(/#{bucket_prefix}/, https_url)
    assert_match(/fog-testfile/, https_url)
  end

  def test_files_get_https_url_whitespace
    directory = @client.directories.get(some_bucket_name)
    https_url = directory.files.get_https_url("fog -testfile", (Time.now + 60).to_i)
    assert_match(/https/, https_url)
    assert_match(/#{bucket_prefix}/, https_url)
    assert_match(/fog\%20-testfile/, https_url)
  end
end
