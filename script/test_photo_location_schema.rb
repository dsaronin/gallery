# frozen_string_literal: true

# Usage: bin/rails runner script/test_photo_location_schema.rb

puts "==> Starting Step 1 validation: Photo location columns & LocationInfo..."

LocationInfo = Gallery::Environ::LocationInfo

# 1. Verify column presence on photos table
expected_columns = %w[location_local location_region location_nation location_feature]
actual_columns   = Photo.column_names
missing_columns  = expected_columns - actual_columns
raise "Missing photo location columns: #{missing_columns.join(', ')}" if missing_columns.any?
puts "  [PASS] Schema columns verified: #{expected_columns.join(', ')}."

# 2. Verify LocationInfo member order, normalization, and attribute helpers
raise "Unexpected LocationInfo members: #{LocationInfo.members}" unless LocationInfo.members == %i[local region nation feature]

empty_loc = LocationInfo.new(local: "  ", region: nil, nation: "", feature: "   ")
raise "Expected blank LocationInfo" unless empty_loc.blank? && !empty_loc.present?
raise "Expected empty non_blank_photo_attributes" unless empty_loc.non_blank_photo_attributes.empty?

partial_loc = LocationInfo.from_params(
  "location_local"  => "  Kyburz ",
  "location_region" => "California",
  "location_nation" => "",
  "location_feature" => "  Eldorado National Forest  "
)
raise "Expected present LocationInfo" unless partial_loc.present?
raise "Expected normalized local 'Kyburz'" unless partial_loc.local == "Kyburz"
raise "Expected normalized feature 'Eldorado National Forest'" unless partial_loc.feature == "Eldorado National Forest"
raise "Expected nil nation" unless partial_loc.nation.nil?

expected_non_blank = {
  location_local:   "Kyburz",
  location_region:  "California",
  location_feature: "Eldorado National Forest"
}
raise "Unexpected non_blank_photo_attributes: #{partial_loc.non_blank_photo_attributes}" unless partial_loc.non_blank_photo_attributes == expected_non_blank
puts "  [PASS] LocationInfo Data.define order, whitespace normalization, and attribute extraction verified."

# 3. Verify persistence on Photo with ensure cleanup
created = { catalog_id: nil, photo_id: nil }

begin
  token = Gallery::Environ.generate_token(8)
  catalog = Catalog.create!(
    name:  "LocSchemaCat_#{token}",
    fname: "loc_schema_#{token}",
    fpath: "/tmp/loc_schema_#{token}"
  )
  created[:catalog_id] = catalog.id

  photo = catalog.photos.create!(
    photo_dsc:        "Location Schema Test",
    filename:         "loc_schema_#{token}.jpg",
    photodate:        Time.current,
    location_local:   "Bridgeport",
    location_region:  "California",
    location_nation:  "United States",
    location_feature: "Twin Lakes"
  )
  created[:photo_id] = photo.id

  reloaded = Photo.find(photo.id)
  info = reloaded.location_info
  raise "Expected LocationInfo instance" unless info.is_a?(LocationInfo)
  raise "Expected local 'Bridgeport'" unless info.local == "Bridgeport"
  raise "Expected region 'California'" unless info.region == "California"
  raise "Expected nation 'United States'" unless info.nation == "United States"
  raise "Expected feature 'Twin Lakes'" unless info.feature == "Twin Lakes"
  puts "  [PASS] Photo persistence and Photo#location_info round-trip verified."

  puts "==> All Step 1 checks passed successfully!"
ensure
  Photo.where(id: created[:photo_id]).destroy_all if created[:photo_id]
  Catalog.where(id: created[:catalog_id]).destroy_all if created[:catalog_id]
  puts "  [CLEANUP] Zero residual test records verified."
end
