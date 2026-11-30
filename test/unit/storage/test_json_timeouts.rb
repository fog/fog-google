require "helpers/test_helper"
require "google/apis/storage_v1"
require "google/apis/iamcredentials_v1"

class TestStorageJSONTimeouts < Minitest::Test
  def setup
    Fog.unmock!
  end

  def teardown
    Fog.mock!
  end

  def json_key
    {
      type: "service_account",
      client_email: "test@test-project.iam.gserviceaccount.com",
      private_key: OpenSSL::PKey::RSA.new(2048).to_pem
    }.to_json
  end

  def build_client(options = {})
    Fog::Google::StorageJSON::Real.new(
      { google_project: "test-project", google_json_key_string: json_key }.merge(options)
    )
  end

  def client_timeouts(service)
    options = service.client_options
    [options.open_timeout_sec, options.read_timeout_sec, options.send_timeout_sec]
  end

  def auth_request_options(client)
    connection = client.storage_json.authorization.build_default_connection
    return nil if connection.nil?

    request = connection.options
    [request.open_timeout, request.read_timeout, request.write_timeout]
  end

  def test_no_timeouts_by_default
    client = build_client

    assert_equal [nil, nil, nil], client_timeouts(client.storage_json)
    assert_nil auth_request_options(client)
  end

  def test_timeout_sec_options
    client = build_client(open_timeout_sec: 5, read_timeout_sec: 30, send_timeout_sec: 40)

    assert_equal [5, 30, 40], client_timeouts(client.storage_json)
    assert_equal [5, 30, 40], auth_request_options(client)
  end

  def test_connection_options_timeouts
    client = build_client(connection_options: { connect_timeout: 10, read_timeout: 30, write_timeout: 60 })

    assert_equal [10, 30, 60], client_timeouts(client.storage_json)
    assert_equal [10, 30, 60], auth_request_options(client)
  end

  def test_timeout_sec_options_take_precedence
    client = build_client(
      open_timeout_sec: 5,
      connection_options: { connect_timeout: 10, read_timeout: 30 }
    )

    assert_equal [5, 30, nil], client_timeouts(client.storage_json)
    assert_equal [5, 30, nil], auth_request_options(client)
  end

  def test_application_default_credentials
    credentials = Google::Auth::ServiceAccountCredentials.make_creds(json_key_io: StringIO.new(json_key))

    ::Google::Auth.stub(:get_application_default, credentials) do
      Fog::Google::StorageJSON::Real.new(
        google_project: "test-project",
        google_application_default: true,
        open_timeout_sec: 5
      )
    end

    assert_equal 5, credentials.build_default_connection.options.open_timeout
  end

  def test_google_auth_credentials_are_not_changed
    credentials = Google::Auth::ServiceAccountCredentials.make_creds(json_key_io: StringIO.new(json_key))

    Fog::Google::StorageJSON::Real.new(
      google_project: "test-project",
      google_auth: credentials,
      open_timeout_sec: 5
    )

    assert_nil credentials.build_default_connection
  end

  def test_iam_service_timeouts
    client = build_client(connection_options: { connect_timeout: 10, read_timeout: 30 })
    iam_service = client.send(:iam_service)

    assert_equal [10, 30, nil], client_timeouts(iam_service)
    assert_equal 10, iam_service.authorization.build_default_connection.options.open_timeout
  end

  def test_storage_json_accepts_connection_options
    Fog::Logger.stub(:warning, ->(message) { flunk("unexpected warning: #{message}") }) do
      Fog::Storage.new(
        provider: "google",
        google_project: "test-project",
        google_json_key_string: json_key,
        connection_options: { connect_timeout: 10 }
      )
    end
  end
end
