module Fog
  module Google
    class StorageJSON
      class File < Fog::Model
        identity :key, :aliases => ["Key", :name]

        attribute :acl
        attribute :uniform
        attribute :predefined_acl,      :aliases => ["predefinedAcl", :predefined_acl]
        attribute :cache_control,       :aliases => ["cacheControl", :cache_control]
        attribute :content_disposition, :aliases => ["contentDisposition", :content_disposition]
        attribute :content_encoding,    :aliases => ["contentEncoding", :content_encoding]
        attribute :content_length,      :aliases => ["size", :size], :type => :integer
        attribute :content_md5,         :aliases => ["md5Hash", :md5_hash]
        attribute :content_type,        :aliases => ["contentType", :content_type]
        attribute :crc32c
        attribute :etag,                :aliases => ["etag", :etag]
        attribute :time_created,        :aliases => ["timeCreated", :time_created]
        attribute :last_modified,       :aliases => ["updated", :updated]
        attribute :generation
        attribute :metageneration
        attribute :metadata,            :aliases => ["metadata", :metadata]
        attribute :self_link,           :aliases => ["selfLink", :self_link]
        attribute :media_link,          :aliases => ["mediaLink", :media_link]
        attribute :owner
        attribute :storage_class, :aliases => "storageClass"

        # attribute :body

        # Attributes that a download response describes in its headers. If the
        # response left one out, as a ranged download can with the checksums,
        # reading it loads the resource.
        DOWNLOAD_ATTRIBUTES = %i(
          content_type etag generation metageneration storage_class
          content_length crc32c content_md5
        ).freeze

        DOWNLOAD_ATTRIBUTES.each do |name|
          define_method(name) do
            load_resource if attributes[name].nil?
            attributes[name]
          end
        end

        # Attributes that a download response does not describe. A file from
        # Files#get loads them with one metadata request when first read.
        RESOURCE_ATTRIBUTES = %i(
          acl cache_control content_disposition content_encoding time_created
          last_modified metadata self_link media_link owner
        ).freeze

        RESOURCE_ATTRIBUTES.each do |name|
          define_method(name) do
            load_resource
            attributes[name]
          end
        end

        # Preconditions guard only the download that Files#get sends. Once the
        # object changes, a later read with them would fail or be skipped, so
        # neither the metadata request nor reload sends them.
        GET_PRECONDITIONS = %i(
          if_generation_match if_generation_not_match
          if_metageneration_match if_metageneration_not_match
        ).freeze

        # The HTTP precondition headers, which a caller can pass to Files#get
        # in :header. See https://www.rfc-editor.org/rfc/rfc9110#section-13.1
        PRECONDITION_HEADERS = %w(
          if-match if-none-match if-modified-since if-unmodified-since if-range
        ).freeze

        # Called by Files#get. Keeps the options for reload, without the
        # preconditions, and defers the metadata request unless it was sent.
        def read_by_get(options = {})
          @get_options = without_preconditions(options)
          defer_resource(@get_options) unless options[:fetch_metadata]
        end

        # Shows what is loaded, without sending the metadata request
        def inspect
          request = @resource_request
          @resource_request = nil
          super
        ensure
          @resource_request = request
        end

        # Reads the object again with the options given to Files#get, such as
        # :generation, :projection, :fetch_metadata and request headers. The
        # preconditions are left out, the HTTP precondition headers included.
        # Unsaved changes are dropped, the body and a staged ACL included, so
        # the body and the attributes describe the same version of the object.
        #
        # Fog::Model#reload can't be used here. It passes every attribute to
        # its writer, and predefined_acl= rejects nil. It also keeps the old
        # body.
        #
        # @return [self, nil] nil if the object no longer exists
        def reload
          requires :directory, :key

          file = collection.get(key, @get_options || {})
          return unless file

          attributes.replace(file.attributes)
          @resource_request = file.resource_request
          @resource_outdated = false
          @predefined_acl = nil
          self
        end

        # https://cloud.google.com/storage/docs/access-control/lists#predefined-acls
        VALID_PREDEFINED_ACLS = [
          "authenticatedRead",
          "bucketOwnerFullControl",
          "bucketOwnerRead",
          "private",
          "projectPrivate",
          "publicRead",
          "publicReadWrite"
        ].freeze

        def uniform=(enable)
          @uniform=enable
        end

        def predefined_acl=(new_predefined_acl)
          unless VALID_PREDEFINED_ACLS.include?(new_predefined_acl)
            raise ArgumentError.new("acl must be one of [#{VALID_PREDEFINED_ACLS.join(', ')}]")
          end
          @predefined_acl = new_predefined_acl
        end

        def body
          return attributes[:body] if attributes.key?(:body)

          file = collection.get(identity)

          attributes[:body] =
            if file
              file.attributes[:body]
            else
              ""
            end
        end

        def body=(new_body)
          attributes[:body] = new_body
        end

        attr_reader :directory

        # Returns the copy, built from the object resource that the copy
        # request returns. Its body is downloaded when first read.
        def copy(target_directory_key, target_file_key, options = {})
          requires :directory, :key
          object = service.copy_object(directory.key, key, target_directory_key, target_file_key, options)
          target_directory = service.directories.new(:key => target_directory_key)
          target_directory.files.new(object.to_h)
        end

        def destroy
          requires :directory, :key
          service.delete_object(directory.key, key)
          true
        rescue ::Google::Apis::ClientError => e
          raise e unless e.status_code == 404
          false
        end

        def public=(new_public)
          unless new_public.nil?
            if new_public
              @predefined_acl = "publicRead"
            else
              @predefined_acl = "projectPrivate"
            end
          end
          new_public
        end

        def public_url
          requires :directory, :key
          "#{service.bucket_base_url}#{directory.key}/#{key}"
        end

        FILE_INSERTABLE_FIELDS = %i(
          content_type
          predefined_acl
          cache_control
          content_disposition
          content_encoding
          metadata
        ).freeze

        def save
          requires :body, :directory, :key

          # Keeps the stored metadata and cache control of a file from Files#get
          load_resource
          if @resource_outdated
            raise Fog::Errors::NotFound.new(
              "#{key} was changed or deleted after it was read, so its stored " \
              "attributes can't be kept. Read it again before saving."
            )
          end

          options = Hash[
            FILE_INSERTABLE_FIELDS.map { |k| [k, attributes[k]] }
                                  .reject { |pair| pair[1].nil? }
          ]

          options[:predefined_acl] ||= @predefined_acl unless @uniform

          service.put_object(directory.key, key, body, **options)
          # The write replaced the generation that get may have pinned, so
          # reload reads the latest one
          @get_options&.delete(:generation)
          self.content_length = Fog::Storage.get_body_size(body)
          self.content_type ||= Fog::Storage.get_content_type(body)
          true
        end

        # params[:expires] : Eg: Time.now to integer value.
        def url(expires, options = {})
          requires :key
          collection.get_https_url(key, expires, options)
        end

        protected

        # The pending metadata request, which reload takes over from a fresh file
        attr_reader :resource_request

        private

        attr_writer :directory

        # Remembers the object that was downloaded, so the rest is loaded from
        # it even if the key changes later. The request asks for the
        # generation and metageneration that were downloaded, so every
        # attribute describes one version of the object. That exact match
        # takes the place of the caller's preconditions, which the download
        # already passed. GCS can ignore ifMetagenerationMatch when
        # ifMetagenerationNotMatch is sent with it. The request also takes the
        # other options given to get, such as :projection.
        def defer_resource(options)
          options = options.reject { |name, _| name == :fetch_metadata }
          version = { :generation => generation, :if_metageneration_match => metageneration }
          @resource_request = [directory.key, key, options.merge(version.reject { |_, value| value.nil? })]
        end

        def without_preconditions(options)
          options = options.reject { |name, _| GET_PRECONDITIONS.include?(name) }
          return options unless options[:header]

          header = options[:header].reject { |name, _| PRECONDITION_HEADERS.include?(name.to_s.downcase) }
          options.merge(:header => header)
        end

        # Loads the attributes once, from the version of the object that was
        # downloaded. Attributes that are already set are kept. A request that
        # fails is sent again on the next read, unless the object changed: a
        # 404 means the generation is gone, a 412 that its metadata changed.
        # Neither can succeed later, so the attributes stay nil and save
        # raises until the file is read again.
        def load_resource
          return unless @resource_request

          bucket_name, object_name, options = @resource_request
          resource = service.get_object_metadata(bucket_name, object_name, options).to_h
          @resource_request = nil

          resource.each do |name, value|
            attribute = self.class.aliases[name] || name
            merge_attributes(name => value) unless attributes.key?(attribute)
          end
        rescue ::Google::Apis::ClientError => e
          raise e unless [404, 412].include?(e.status_code)

          @resource_request = nil
          @resource_outdated = true
        end
      end
    end
  end
end
