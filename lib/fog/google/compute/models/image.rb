module Fog
  module Google
    class Compute
      class Image < Fog::Model
        identity :name

        attribute :archive_size_bytes, :aliases => "archiveSizeBytes"
        attribute :creation_timestamp, :aliases => "creationTimestamp"
        attribute :deprecated
        attribute :description
        attribute :disk_size_gb, :aliases => "diskSizeGb"
        attribute :family
        attribute :guest_os_features, :aliases => "guestOsFeatures"
        attribute :id
        attribute :image_encryption_key, :aliases => "imageEncryptionKey"
        attribute :kind
        attribute :licenses

        # A RawDisk, e.g. -
        # {
        #   :source         => url_to_gcs_file,
        #   :container_type => 'TAR',
        #   :sha1Checksum   => ,
        # }
        attribute :raw_disk, :aliases => "rawDisk"

        attribute :self_link, :aliases => "selfLink"
        attribute :source_disk, :aliases => "sourceDisk"
        attribute :source_disk_encryption_key, :aliases => "sourceDiskEncryptionKey"
        attribute :source_disk_id, :aliases => "sourceDiskId"
        attribute :source_image, :aliases => "sourceImage"
        attribute :source_image_encryption_key, :aliases => "sourceImageEncryptionKey"
        attribute :source_image_id, :aliases => "sourceImageId"
        attribute :source_type, :aliases => "sourceType"
        attribute :status

        # This attribute is not available in the representation of an
        # 'image' returned by the GCE server (see GCE API). However,
        # images are a global resource and a user can query for images
        # across projects. Therefore we try to remember which project
        # the image belongs to by tracking it in this attribute.
        attribute :project

        READY_STATE = "READY".freeze

        # Returns the project that owns the image. Falls back to the project
        # in self_link when the attribute was not set, for example on an
        # image built from a raw API response.
        def project
          attributes[:project] || project_from_self_link
        end

        def ready?
          status == READY_STATE
        end

        def destroy(async = true)
          data = service.delete_image(name)
          operation = Fog::Google::Compute::Operations.new(:service => service)
                                                      .get(data.name)
          operation.wait_for { ready? } unless async
          operation
        end

        def reload
          requires :name
          data = service.get_image(name, project)
          merge_attributes(data.to_h)
          self
        end

        def save
          requires :name

          data = service.insert_image(name, attributes)
          operation = Fog::Google::Compute::Operations.new(:service => service)
                                                      .get(data.name)
          operation.wait_for { ready? }

          if operation.error?
            msg = "Error creating image #{name}."

            err = operation.primary_error
            msg = "#{msg} #{err.message_pretty}" unless err.nil?

            raise Fog::Errors::Error.new(msg)
          end

          reload
        end

        def resource_url
          "#{project}/global/images/#{name}"
        end

        private

        def project_from_self_link
          return if self_link.nil?

          match = self_link.match(%r{/projects/([^/]+)/global/images/})
          match && match[1]
        end
      end
    end
  end
end
