module Fog
  module Google
    class StorageJSON
      class Real
        # Fetch metadata for an object in Google Storage
        #
        # @param bucket_name [String] Name of bucket to read from
        # @param object_name [String] Name of object to read
        # @param options [Hash] Optional parameters
        # @option options [Integer] :generation Selects a specific revision of the object
        # @option options [Integer] :if_generation_match
        #   Makes the operation conditional on whether the object's current generation matches the given value.
        # @option options [Integer] :if_generation_not_match
        #   Makes the operation conditional on whether the object's current generation does not match the given value.
        # @option options [Integer] :if_metageneration_match
        #   Makes the operation conditional on whether the object's current metageneration matches the given value.
        # @option options [Integer] :if_metageneration_not_match
        #   Makes the operation conditional on whether the object's current metageneration does not match the given value.
        # @option options [String] :projection Set of properties to return
        # @see https://cloud.google.com/storage/docs/json_api/v1/objects/get
        #
        # @return [Google::Apis::StorageV1::Object]
        def get_object_metadata(bucket_name, object_name, options = {})
          raise ArgumentError.new("bucket_name is required") unless bucket_name
          raise ArgumentError.new("object_name is required") unless object_name

          request_options = ::Google::Apis::RequestOptions.default.merge(options)
          @storage_json.get_object(bucket_name, object_name,
                                   :generation => options[:generation],
                                   :if_generation_match => options[:if_generation_match],
                                   :if_generation_not_match => options[:if_generation_not_match],
                                   :if_metageneration_match => options[:if_metageneration_match],
                                   :if_metageneration_not_match => options[:if_metageneration_not_match],
                                   :projection => options[:projection],
                                   :options => request_options)
        end
      end

      class Mock
        def get_object_metadata(_bucket_name, _object_name, _options = {})
          # :no-coverage:
          Fog::Mock.not_implemented
          # :no-coverage:
        end
      end
    end
  end
end
