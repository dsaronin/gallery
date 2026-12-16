# frozen_string_literal: true

# -----------------------------------------------------------------------------
# GALLERY: GangLocatable Concern
# File: app/models/concerns/gang_locatable.rb
#
# PURPOSE:
# Provides bulk assignment of structured geographic location fields
# (location_local, location_region, location_nation, location_feature)
# across all member Photo records in a Catalog.
# -----------------------------------------------------------------------------

module GangLocatable
  extend ActiveSupport::Concern

  GangLocationResult = Data.define(:location, :total_count, :updated_count, :skipped_count)

  def first_geotagged_photo
    photos.where.not(latitude: nil, longitude: nil).order(:id).first
  end

  # Assigns `location_info` across distinct photos in the catalog.
  # By default, only non-blank fields in `location_info` are written so existing
  # per-photo values on omitted fields are preserved.
  def gang_assign_location!(location_info, overwrite_blanks: false)
    unless location_info.is_a?(::Gallery::Environ::LocationInfo)
      raise ArgumentError, "Expected a Gallery::Environ::LocationInfo instance"
    end

    target_ids = photos.distinct.pluck(:id)
    return empty_location_result(location_info) if target_ids.empty?

    attrs = overwrite_blanks ? location_info.to_photo_attributes : location_info.non_blank_photo_attributes
    return skipped_all_result(location_info, target_ids.size) if attrs.empty?

    already_matching_count = count_matching_photos(target_ids, attrs)
    updated_count          = target_ids.size - already_matching_count

    apply_location_attributes!(target_ids, attrs) if updated_count.positive?

    GangLocationResult.new(
      location:      location_info,
      total_count:   target_ids.size,
      updated_count: updated_count,
      skipped_count: already_matching_count
    )
  end

  private

  def empty_location_result(location_info)
    GangLocationResult.new(location: location_info, total_count: 0, updated_count: 0, skipped_count: 0)
  end

  def skipped_all_result(location_info, total_count)
    GangLocationResult.new(location: location_info, total_count: total_count, updated_count: 0, skipped_count: total_count)
  end

  def count_matching_photos(target_ids, attrs)
    Photo.where(id: target_ids).where(attrs).count
  end

  def apply_location_attributes!(target_ids, attrs)
    ActiveRecord::Base.transaction do
      Photo.where(id: target_ids).update_all(attrs.merge(updated_at: Time.current))
    end
  end
end
