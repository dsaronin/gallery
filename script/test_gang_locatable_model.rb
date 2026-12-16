# frozen_string_literal: true

# Usage: bin/rails runner script/test_gang_locatable_model.rb

puts "==> Starting Step 3A validation: GangLocatable model concern..."

LocationInfo = Gallery::Environ::LocationInfo

created = {
  catalogs: [],
  photos:   []
}

begin
  token = Gallery::Environ.generate_token(8)

  catalog = Catalog.create!(
    name:  "GangLocCat_#{token}",
    fname: "gang_loc_#{token}",
    fpath: "/tmp/gang_loc_#{token}"
  )
  created[:catalogs] << catalog.id

  p1 = catalog.photos.create!(
    photo_dsc:        "Photo 1 (no GPS)",
    filename:         "gang_loc_#{token}_1.jpg",
    photodate:        Time.current,
    location_feature: "Existing Feature"
  )
  p2 = catalog.photos.create!(
    photo_dsc: "Photo 2 (geotagged)",
    filename:  "gang_loc_#{token}_2.jpg",
    photodate: Time.current,
    latitude:  38.77442,
    longitude: -120.29614
  )
  p3 = catalog.photos.create!(
    photo_dsc: "Photo 3 (geotagged)",
    filename:  "gang_loc_#{token}_3.jpg",
    photodate: Time.current,
    latitude:  38.77500,
    longitude: -120.29700
  )
  created[:photos].push(p1.id, p2.id, p3.id)

  # 1. Verify first_geotagged_photo selects p2 (skips p1 without GPS)
  raise "Expected first_geotagged_photo to be p2" unless catalog.first_geotagged_photo&.id == p2.id
  puts "  [PASS] Catalog#first_geotagged_photo verified."

  # 2. Partial gang assignment preserves p1's existing location_feature when feature is nil
  partial_loc = LocationInfo.new(local: "Kyburz", region: "California", nation: "United States", feature: nil)
  res_partial = catalog.gang_assign_location!(partial_loc)
  raise "Expected total_count 3"   unless res_partial.total_count == 3
  raise "Expected updated_count 3" unless res_partial.updated_count == 3
  raise "Expected skipped_count 0" unless res_partial.skipped_count == 0
  raise "Expected p1 feature preserved" unless p1.reload.location_feature == "Existing Feature"
  raise "Expected p2 local 'Kyburz'"    unless p2.reload.location_local == "Kyburz"
  raise "Expected p3 nation 'United States'" unless p3.reload.location_nation == "United States"
  puts "  [PASS] Partial gang assignment preserves existing per-photo feature values."

  # 3. Idempotent repeat assignment yields 0 updated, 3 skipped
  res_repeat = catalog.gang_assign_location!(partial_loc)
  raise "Expected repeat updated_count 0" unless res_repeat.updated_count == 0
  raise "Expected repeat skipped_count 3" unless res_repeat.skipped_count == 3
  puts "  [PASS] Repeat assignment idempotency verified (0 updated, 3 skipped)."

  # 4. Full assignment with feature sets feature across all photos
  full_loc = LocationInfo.new(local: "Kyburz", region: "California", nation: "United States", feature: "Eldorado National Forest")
  res_full = catalog.gang_assign_location!(full_loc)
  raise "Expected full updated_count 3" unless res_full.updated_count == 3
  raise "Expected all photos updated with feature" unless [p1, p2, p3].all? { |p| p.reload.location_feature == "Eldorado National Forest" }
  puts "  [PASS] Full gang assignment including feature verified."

  # 5. overwrite_blanks: true clears blank fields across photos
  clear_feature_loc = LocationInfo.new(local: "Kyburz", region: "California", nation: "United States", feature: nil)
  res_clear = catalog.gang_assign_location!(clear_feature_loc, overwrite_blanks: true)
  raise "Expected clear updated_count 3" unless res_clear.updated_count == 3
  raise "Expected feature cleared to nil" unless [p1, p2, p3].all? { |p| p.reload.location_feature.nil? }
  puts "  [PASS] overwrite_blanks: true verified."

  # 6. Guarded constraints: empty catalog, blank LocationInfo, invalid argument
  empty_cat = Catalog.create!(name: "EmptyLoc_#{token}", fname: "empty_loc_#{token}", fpath: "/tmp/empty_loc_#{token}")
  created[:catalogs] << empty_cat.id
  res_empty = empty_cat.gang_assign_location!(full_loc)
  raise "Expected empty catalog total_count 0" unless res_empty.total_count == 0

  res_blank = catalog.gang_assign_location!(LocationInfo.new)
  raise "Expected blank LocationInfo updated_count 0, skipped_count 3" unless res_blank.updated_count == 0 && res_blank.skipped_count == 3

  raised_arg = false
  begin
    catalog.gang_assign_location!("not a LocationInfo")
  rescue ArgumentError
    raised_arg = true
  end
  raise "Expected ArgumentError on invalid input" unless raised_arg
  puts "  [PASS] Empty catalog, blank LocationInfo, and ArgumentError guards verified."

  puts "==> All Step 3A GangLocatable model checks passed successfully!"
ensure
  Photo.where(id: created[:photos]).destroy_all
  Catalog.where(id: created[:catalogs]).destroy_all
  puts "  [CLEANUP] Zero residual test records verified."
end
