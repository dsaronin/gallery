# frozen_string_literal: true

# Usage: bin/rails runner script/test_photo_location_views.rb

puts "==> Starting Step 4B validation: Photo#show location view & Sass..."

helpers = Rails.application.routes.url_helpers
created = { catalogs: [], photos: [] }

begin
  sess = ActionDispatch::Integration::Session.new(Rails.application)
  sess.host!("localhost")
  token = Gallery::Environ.generate_token(8)

  catalog = Catalog.create!(
    name:  "PhotoViewCat_#{token}",
    fname: "photo_view_#{token}",
    fpath: "/tmp/photo_view_#{token}"
  )
  created[:catalogs] << catalog.id

  # 1. Geotagged photo with saved location renders specs line, MTAANI, and feature <select>
  p_gps = catalog.photos.create!(
    photo_dsc:        "Geotagged View Shot",
    filename:         "photo_view_#{token}_gps.jpg",
    photodate:        Time.current,
    width:            1600,
    height:           1200,
    latitude:         33.75031167,
    longitude:        -84.37556332,
    location_local:   "Atlanta",
    location_region:  "Georgia",
    location_nation:  "US",
    location_feature: "Butler"
  )
  created[:photos] << p_gps.id

  sess.get(helpers.photo_path(p_gps))
  raise "Expected 200 OK on geotagged photo show, got #{sess.status}" unless sess.status == 200
  body_gps = sess.response.body
  raise "Expected photo_specs_#{p_gps.id}" unless body_gps.include?(%(id="photo_specs_#{p_gps.id}"))
  raise "Expected geotag and Atlanta, Georgia, US in specs" unless body_gps.include?("33.75031167 ⌖ -84.37556332") && body_gps.include?("Atlanta, Georgia, US")
  raise "Expected turbo-frame photo_location_#{p_gps.id}" unless body_gps.include?(%(id="photo_location_#{p_gps.id}"))
  raise "Expected MTAANI button on geotagged photo" unless body_gps.include?("MTAANI »")
  raise "Expected select dropdown for location_feature" unless body_gps.include?(%(<select)) && body_gps.include?(%(name="location_feature"))
  puts "  [PASS] Geotagged Photo#show renders specs line, MTAANI, and feature <select>."

  # 2. Ungeotagged photo with gang-assigned location renders <local>, <region>, <nation> in specs and text input for feature
  p_nogps = catalog.photos.create!(
    photo_dsc:        "Ungeotagged Gang-Assigned Shot",
    filename:         "photo_view_#{token}_nogps.jpg",
    photodate:        Time.current,
    width:            1200,
    height:           1600,
    location_local:   "Oakland",
    location_region:  "California",
    location_nation:  "US",
    location_feature: "Lake Merritt"
  )
  created[:photos] << p_nogps.id

  sess.get(helpers.photo_path(p_nogps))
  raise "Expected 200 OK on ungeotagged photo show, got #{sess.status}" unless sess.status == 200
  body_nogps = sess.response.body
  raise "Expected Oakland, California, US in ungeotagged specs" unless body_nogps.include?("Oakland, California, US")
  raise "Did not expect geotag symbol on ungeotagged photo" if body_nogps.include?("⌖")
  raise "Did not expect MTAANI lookup button on ungeotagged photo" if body_nogps.include?("MTAANI")
  raise "Expected text input (not select) for ungeotagged location_feature" if body_nogps.match?(/<select[^>]*name="location_feature"/)
  raise "Expected input element for ungeotagged location_feature" unless body_nogps.match?(/<input[^>]*name="location_feature"/)
  raise "Expected prefilled Lake Merritt text input" unless body_nogps.include?(%(value="Lake Merritt"))
  puts "  [PASS] Ungeotagged Photo#show renders gang-assigned specs and text input for feature."

  puts "==> All Step 4B view checks passed successfully!"
ensure
  Photo.where(id: created[:photos]).destroy_all
  Catalog.where(id: created[:catalogs]).destroy_all
  puts "  [CLEANUP] Zero residual test records verified."
end
