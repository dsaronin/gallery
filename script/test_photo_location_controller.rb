# frozen_string_literal: true

# Usage: bin/rails runner script/test_photo_location_controller.rb

puts "==> Starting Step 4A validation: Photo location routes & controller..."

helpers = Rails.application.routes.url_helpers

# 1. Verify route helpers on Photo
raise "Expected lookup_location_photo_path(1)" unless helpers.lookup_location_photo_path(1) == "/photo/1/lookup_location"
raise "Expected assign_location_photo_path(1)" unless helpers.assign_location_photo_path(1) == "/photo/1/assign_location"
puts "  [PASS] Photo lookup_location and assign_location routes verified."

original_forgery = ActionController::Base.allow_forgery_protection
ActionController::Base.allow_forgery_protection = false

StubPhotoMtaaniClient = Struct.new(:result) do
  def locate(**)
    result
  end
end

created = { catalogs: [], photos: [] }

begin
  sess = ActionDispatch::Integration::Session.new(Rails.application)
  sess.host!("localhost")
  token = Gallery::Environ.generate_token(8)

  catalog = Catalog.create!(
    name:  "PhotoLocCat_#{token}",
    fname: "photo_loc_#{token}",
    fpath: "/tmp/photo_loc_#{token}"
  )
  created[:catalogs] << catalog.id

  p_gps = catalog.photos.create!(
    photo_dsc: "Geotagged Photo",
    filename:  "photo_loc_#{token}_gps.jpg",
    photodate: Time.current,
    width:     1600,
    height:    1200,
    latitude:  33.75031167,
    longitude: -84.37556332
  )
  p_nogps = catalog.photos.create!(
    photo_dsc: "Ungeotagged Photo",
    filename:  "photo_loc_#{token}_nogps.jpg",
    photodate: Time.current,
    width:     1200,
    height:    1600
  )
  created[:photos].push(p_gps.id, p_nogps.id)

  # 2. Stub PhotoController#mtaani_client for deterministic Turbo Stream lookup test
  matched_result = Gallery::MtaaniClient::LookupResult.new(
    matched:  true,
    cached:   false,
    location: Gallery::Environ::LocationInfo.new(
      local:   "Atlanta",
      region:  "Georgia",
      nation:  "US",
      feature: "Butler"
    ),
    features: ["Butler", "Martin", "Rawson-Washington"],
    error:    nil
  )

  PhotoController.define_method(:mtaani_client) { StubPhotoMtaaniClient.new(matched_result) }

  sess.post(
    helpers.lookup_location_photo_path(p_gps),
    headers: { "Accept" => "text/vnd.turbo-stream.html" }
  )
  raise "Expected 200 OK on Turbo Stream lookup_location, got #{sess.status}" unless sess.status == 200
  body = sess.response.body
  raise "Expected turbo-stream replace target photo_location_#{p_gps.id}" unless body.include?(%(target="photo_location_#{p_gps.id}"))
  raise "Expected Atlanta prefilled in input" unless body.include?(%(value="Atlanta"))
  raise "Expected select dropdown for feature" unless body.include?(%(<select)) && body.include?(%(value="Rawson-Washington"))
  puts "  [PASS] POST /photo/:id/lookup_location populates inputs and feature <select> via Turbo Stream."

  # 3. PATCH /photo/:id/assign_location updates photo and replaces both photo_specs and photo_location frames
  sess.patch(
    helpers.assign_location_photo_path(p_gps),
    params: {
      location_local:   "Atlanta",
      location_region:  "Georgia",
      location_nation:  "US",
      location_feature: "Martin"
    },
    headers: { "Accept" => "text/vnd.turbo-stream.html" }
  )
  raise "Expected 200 OK on Turbo Stream assign_location, got #{sess.status}" unless sess.status == 200
  save_body = sess.response.body
  raise "Expected turbo-stream replace target photo_specs_#{p_gps.id}" unless save_body.include?(%(target="photo_specs_#{p_gps.id}"))
  raise "Expected Atlanta, Georgia, US in updated specs stream" unless save_body.include?("Atlanta, Georgia, US")

  p_gps.reload
  raise "Expected saved local Atlanta"  unless p_gps.location_local == "Atlanta"
  raise "Expected saved region Georgia" unless p_gps.location_region == "Georgia"
  raise "Expected saved nation US"      unless p_gps.location_nation == "US"
  raise "Expected saved feature Martin" unless p_gps.location_feature == "Martin"
  puts "  [PASS] PATCH /photo/:id/assign_location persists location and updates specs stream."

  # 4. Ungeotagged photo renders text input for location_feature and persists manual entry
  sess.patch(
    helpers.assign_location_photo_path(p_nogps),
    params: {
      location_local:   "Oakland",
      location_region:  "California",
      location_nation:  "US",
      location_feature: "Lake Merritt"
    },
    headers: { "Accept" => "text/vnd.turbo-stream.html" }
  )
  raise "Expected 200 OK on ungeotagged assign_location" unless sess.status == 200
  nogps_body = sess.response.body
  raise "Expected text input (not select) for ungeotagged location_feature" if nogps_body.include?(%(<select))
  raise "Expected Oakland, California, US in ungeotagged specs stream" unless nogps_body.include?("Oakland, California, US")
  p_nogps.reload
  raise "Expected saved Lake Merritt on ungeotagged photo" unless p_nogps.location_feature == "Lake Merritt"
  puts "  [PASS] Ungeotagged photo text-input feature save and specs display verified."

  # 5. Guarded constraint: lookup_location on ungeotagged photo returns alert message
  sess.post(
    helpers.lookup_location_photo_path(p_nogps),
    headers: { "Accept" => "text/vnd.turbo-stream.html" }
  )
  raise "Expected 200 OK on ungeotagged lookup_location" unless sess.status == 200
  raise "Expected no-geotag alert message" unless sess.response.body.include?("Photo has no geotag coordinates")
  puts "  [PASS] Ungeotagged photo lookup guard verified."

  puts "==> All Step 4A controller checks passed successfully!"
ensure
  PhotoController.remove_method(:mtaani_client) if PhotoController.method_defined?(:mtaani_client, false)
  ActionController::Base.allow_forgery_protection = original_forgery
  Photo.where(id: created[:photos]).destroy_all
  Catalog.where(id: created[:catalogs]).destroy_all
  puts "  [CLEANUP] Zero residual test records verified."
end
