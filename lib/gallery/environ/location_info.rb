# frozen_string_literal: true

# Gallery:
# Copyright (c) 2026 David S Anderson, All Rights Reserved
#
# Value Object: Gallery::Environ::LocationInfo
# Immutable four-component geographic location descriptor (:local, :region, :nation, :feature).

module Gallery
  class Environ
    LocationInfo = Data.define(:local, :region, :nation, :feature) do
      FIELDS = %i[local region nation feature].freeze

      def initialize(local: nil, region: nil, nation: nil, feature: nil)
        super(
          local:   normalize_component(local),
          region:  normalize_component(region),
          nation:  normalize_component(nation),
          feature: normalize_component(feature)
        )
      end

      def self.from_photo(photo)
        return new if photo.nil?

        new(
          local:   photo.location_local,
          region:  photo.location_region,
          nation:  photo.location_nation,
          feature: photo.location_feature
        )
      end

      def self.from_params(raw)
        return new unless raw.respond_to?(:[])

        new(
          local:   raw[:location_local]   || raw["location_local"]   || raw[:local]   || raw["local"],
          region:  raw[:location_region]  || raw["location_region"]  || raw[:region]  || raw["region"],
          nation:  raw[:location_nation]  || raw["location_nation"]  || raw[:nation]  || raw["nation"],
          feature: raw[:location_feature] || raw["location_feature"] || raw[:feature] || raw["feature"]
        )
      end

      def blank?
        FIELDS.all? { |field| public_send(field).nil? }
      end

      def present?
        !blank?
      end

      def to_display
        [local, region, nation].compact_blank.join(", ").presence
      end

      def to_photo_attributes
        {
          location_local:   local,
          location_region:  region,
          location_nation:  nation,
          location_feature: feature
        }
      end

      def non_blank_photo_attributes
        to_photo_attributes.compact
      end

      private

      def normalize_component(val)
        str = val.to_s.strip
        str.empty? ? nil : str
      end
    end
  end
end
