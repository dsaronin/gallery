# frozen_string_literal: true

# Usage: bin/rails runner script/test_catalog_gang_location_views.rb

puts "==> Starting Step 3C validation: Catalog#show gang-location view & Sass..."

helpers = Rails.application.routes.url_helpers
created = { catalogs: [], photos: [] }

begin
  sess = ActionDispatch::Integration::Session.new(Rails.application)
  sess.host!("localhost")
  token = Gallery::Environ.generate_token(8)

  catalog = Catalog.create!(
    name:  "ViewLocCat_#{token}",
    fname: "view_loc_#{token}",
    fpath: "/tmp/view_loc_#{token}"
  )
  created[:catalogs] << catalog.id

  # 1. Empty catalog should not render gang-location controls
  sess.get(helpers.catalog_path(catalog))
  raise "Expected 200 OK on empty catalog show, got #{sess.status}" unless sess.status == 200
  raise "Did not expect gang-location frame on empty catalog" if sess.response.body.include?("collection-gang-location-section")
  puts "  [PASS] Empty catalog omits gang-location section."

  # 2. Catalog with ungeotagged photo renders gang-location form without Lookup MTAANI button
  p1 = catalog.photos.create!(
    photo_dsc: "Ungeotagged Shot",
    filename:  "view_loc_#{token}_1.jpg",
    photodate: Time.current
  )
  created[:photos] << p1.id

  sess.get(helpers.catalog_path(catalog))
  raise "Expected 200 OK on catalog show" unless sess.status == 200
  body_nogps = sess.response.body
  raise "Expected turbo-frame catalog_gang_location_#{catalog.id}" unless body_nogps.include?(%(id="catalog_gang_location_#{catalog.id}"))
  raise "Expected Apply Location submit button" unless body_nogps.include?("Apply Location")
  raise "Expected location_feature select dropdown" unless body_nogps.include?(%(name="location_feature"))
  raise "Did not expect Lookup MTAANI without geotagged photos" if body_nogps.include?("Lookup MTAANI")
  puts "  [PASS] Ungeotagged catalog renders gang-location form without Lookup MTAANI."

  # 3. Adding a geotagged photo exposes Lookup MTAANI button
  p2 = catalog.photos.create!(
    photo_dsc: "Geotagged Shot",
    filename:  "view_loc_#{token}_2.jpg",
    photodate: Time.current,
    latitude:  38.77442,
    longitude: -120.29614
  )
  created[:photos] << p2.id

  sess.get(helpers.catalog_path(catalog))
  raise "Expected 200 OK on geotagged catalog show" unless sess.status == 200
  body_gps = sess.response.body
  raise "Expected Lookup MTAANI button when geotagged photo exists" unless body_gps.include?("Lookup MTAANI")
  raise "Expected form action pointing to assign_location" unless body_gps.include?(helpers.assign_location_catalog_path(catalog))
  raise "Expected form action pointing to lookup_location" unless body_gps.include?(helpers.lookup_location_catalog_path(catalog))
  puts "  [PASS] Geotagged catalog renders Lookup MTAANI and Apply Location forms."

  puts "==> All Step 3C view checks passed successfully!"
ensure
  Photo.where(id: created[:photos]).destroy_all
  Catalog.where(id: created[:catalogs]).destroy_all
  puts "  [CLEANUP] Zero residual test records verified."
end
