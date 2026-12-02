require "tempfile"

module Fog
  module Google
    class StorageJSON
      class Real
        # Get an object from Google Storage
        # @see https://cloud.google.com/storage/docs/json_api/v1/objects/get
        #
        # @param bucket_name [String] Name of bucket to create object in
        # @param object_name [String] Name of object to create
        # @param generation [Fixnum]
        #   If present, selects a specific revision of this object (as opposed to the latest version, the default).
        # @param ifGenerationMatch [Fixnum]
        #   Makes the operation conditional on whether the object's current generation matches the given value. Setting to 0 makes the operation succeed only if there are no live versions of the object.
        # @param ifGenerationNotMatch [Fixnum]
        #   Makes the operation conditional on whether the object's current generation does not match the given value. If no live object exists, the precondition fails. Setting to 0 makes the operation succeed only if there is a live version of the object.
        # @param ifMetagenerationMatch [Fixnum]
        #   Makes the operation conditional on whether the object's current metageneration matches the given value.
        # @param ifMetagenerationNotMatch [Fixnum]
        #   Makes the operation conditional on whether the object's current metageneration does not match the given value.
        # @param projection [Fixnum]
        #   Set of properties to return
        # @param fetch_metadata [Boolean]
        #   Set to false to skip the metadata request and send only the download,
        #   as Files#get does.
        #   The result then holds only what the download response describes:
        #   see DOWNLOAD_HEADER_ATTRIBUTES, plus the hashes. Custom metadata,
        #   cache control and links are not part of it.
        # @param options [Hash]
        #   Request-specific options
        # @param &block [Proc]
        #   Block to pass a streamed object response to. Expected format is
        #   same as Excon :response_block ({ |chunk, remaining_bytes, total_bytes| ... })
        # @return [Hash] Object metadata with :body attribute set to contents of object
        def get_object(bucket_name, object_name,
                       generation: nil,
                       if_generation_match: nil,
                       if_generation_not_match: nil,
                       if_metageneration_match: nil,
                       if_metageneration_not_match: nil,
                       projection: nil,
                       fetch_metadata: true,
                       **options, &_block)
          raise ArgumentError.new("bucket_name is required") unless bucket_name
          raise ArgumentError.new("object_name is required") unless object_name

          buf = Tempfile.new("fog-google-storage-temp")
          buf.binmode
          buf.unlink

          # The API returns either the object resource or its content, so the
          # full metadata takes a request of its own. The download response
          # describes the object only in its headers.
          request_options = ::Google::Apis::RequestOptions.default.merge(options)
          all_opts = {
            :generation => generation,
            :if_generation_match => if_generation_match,
            :if_generation_not_match => if_generation_not_match,
            :if_metageneration_match => if_metageneration_match,
            :if_metageneration_not_match => if_metageneration_not_match,
            :projection => projection,
            :options => request_options
          }

          object = @storage_json.get_object(bucket_name, object_name, **all_opts).to_h if fetch_metadata
          _io, response = @storage_json.get_object(
            bucket_name,
            object_name,
            **all_opts.merge(:download_dest => buf)
          )
          object ||= object_from_download(bucket_name, object_name, response)

          buf.seek(0)

          if block_given?
            yield buf.read, nil, nil
          else
            object[:body] = buf.read
          end

          object
        ensure
          buf.close! rescue nil
        end

        # Download response headers that match an attribute of the object
        # resource. Content-Type is the served type, which is
        # "application/octet-stream" for an object stored without one.
        DOWNLOAD_HEADER_ATTRIBUTES = {
          "content-type" => :content_type,
          "etag" => :etag,
          "x-goog-generation" => :generation,
          "x-goog-metageneration" => :metageneration,
          "x-goog-storage-class" => :storage_class,
          "x-goog-stored-content-length" => :size
        }.freeze
        DOWNLOAD_HEADER_INTEGERS = %i(generation metageneration size).freeze
        DOWNLOAD_HEADER_HASHES = { "crc32c" => :crc32c, "md5" => :md5_hash }.freeze

        private

        def object_from_download(bucket_name, object_name, response)
          object = { :name => object_name, :bucket => bucket_name }

          DOWNLOAD_HEADER_ATTRIBUTES.each do |header, attribute|
            value = download_header(response, header).first
            next if value.nil?

            value = value.to_i if DOWNLOAD_HEADER_INTEGERS.include?(attribute)
            object[attribute] = value
          end

          # For example "crc32c=29h9zQ==,md5=E3lXMfORe5m4VnthJ2ox7g=="
          download_header(response, "x-goog-hash").join(",").split(",").each do |hash|
            name, value = hash.strip.split("=", 2)
            object[DOWNLOAD_HEADER_HASHES[name]] = value if DOWNLOAD_HEADER_HASHES.key?(name)
          end

          object
        end

        # A header's values are an Array with google-apis-core 0.x (httpclient)
        # and a String with 1.x (Faraday).
        def download_header(response, name)
          return Array(response.header[name]) if response.respond_to?(:header)

          Array(response.headers[name])
        end
      end

      class Mock
        def get_object(_bucket_name, _object_name, _options = {})
          # :no-coverage:
          Fog::Mock.not_implemented
          # :no-coverage:
        end
      end
    end
  end
end
