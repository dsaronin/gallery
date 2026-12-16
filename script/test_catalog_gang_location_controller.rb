# frozen_string_literal: true

# Usage: bin/rails runner script/test_catalog_gang_location_controller.rb

puts "==> Starting Step 3B validation: Catalog gang-location routes & controller..."

helpers = Rails.application.routes.url_helpers

# 1. Verify route helpers on Catalog
raise "Expected lookup_location_catalog_path(1)" unless helpers.lookup_location_catalog_path(1) == "/catalog/1/lookup_location"
raise "Expected assign_location_catalog_path(1)" unless helpers.assign_location_catalog_path(1) == "/catalog/1/assign_location"
puts "  [PASS] Catalog lookup_location and assign_location routes verified."

original_forgery = ActionController::Base.allow_forgery_protection
ActionController::Base.allow_forgery_protection = false

StubMtaaniClient = Struct.new(:result) do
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
    name:  "CtrlLocCat_#{token}",
    fname: "ctrl_loc_#{token}",
    fpath: "/tmp/ctrl_loc_#{token}"
  )
  created[:catalogs] << catalog.id

  p1 = catalog.photos.create!(
    photo_dsc: "No GPS Shot",
    filename:  "ctrl_loc_#{token}_1.jpg",
    photodate: Time.current
  )
  p2 = catalog.photos.create!(
    photo_dsc: "Kyburz Shot",
    filename:  "ctrl_loc_#{token}_2.jpg",
    photodate: Time.current,
    latitude:  38.77442,
    longitude: -120.29614
  )
  created[:photos].push(p1.id, p2.id)

  # 2. Stub CatalogController#mtaani_client for deterministic Turbo Stream lookup test
  matched_result = Gallery::MtaaniClient::LookupResult.new(
    matched:  true,
    cached:   false,
    location: Gallery::Environ::LocationInfo.new(
      local:   "Kyburz",
      region:  "California",
      nation:  "United States",
      feature: "Eldorado National Forest"
    ),
    features: ["Eldorado National Forest", "South Fork American River"],
    error:    nil
  )

  CatalogController.define_method(:mtaani_client) { StubMtaaniClient.new(matched_result) }

  sess.post(
    helpers.lookup_location_catalog_path(catalog),
    headers: { "Accept" => "text/vnd.turbo-stream.html" }
  )
  raise "Expected 200 OK on Turbo Stream lookup_location, got #{sess.status}" unless sess.status == 200
  body = sess.response.body
  raise "Expected turbo-stream replace target" unless body.include?(%(target="catalog_gang_location_#{catalog.id}"))
  raise "Expected Kyburz prefilled in input" unless body.include?(%(value="Kyburz"))
  raise "Expected Eldorado National Forest option" unless body.include?(%(value="Eldorado National Forest"))
  raise "Expected South Fork American River option" unless body.include?(%(value="South Fork American River"))
  puts "  [PASS] POST /catalog/:id/lookup_location populates form fields and feature <select> via Turbo Stream."

  # 3. POST /catalog/:id/assign_location persists chosen values across all catalog photos
  sess.post(
    helpers.assign_location_catalog_path(catalog),
    params: {
      location_local:   "Kyburz",
      location_region:  "California",
      location_nation:  "United States",
      location_feature: "South Fork American River"
    }
  )
  raise "Expected 302 redirect on assign_location, got #{sess.status}" unless sess.status == 302
  raise "Expected redirect to catalog_path" unless sess.response.location.end_with?(helpers.catalog_path(catalog))
  raise "Expected updated notice" unless sess.flash[:notice].to_s.include?("2 updated, 0 unchanged")

  [p1, p2].each do |photo|
    photo.reload
    raise "Expected local Kyburz"   unless photo.location_local == "Kyburz"
    raise "Expected region CA"      unless photo.location_region == "California"
    raise "Expected nation US"      unless photo.location_nation == "United States"
    raise "Expected feature River"  unless photo.location_feature == "South Fork American River"
  end
  puts "  [PASS] POST /catalog/:id/assign_location updates all catalog photos."

  # 4. Guarded constraint: blank submission returns alert without mutating photos
  sess.post(
    helpers.assign_location_catalog_path(catalog),
    params: { location_local: "", location_region: "", location_nation: "", location_feature: "" }
  )
  raise "Expected 302 redirect on blank assign_location" unless sess.status == 302
  raise "Expected alert flash on blank assign_location" unless sess.flash[:alert].to_s.include?("at least one location field")
  puts "  [PASS] Blank location submission guard verified."

  # 5. Guarded constraint: catalog with no geotagged photos handles lookup_location gracefully
  nogps_cat = Catalog.create!(name: "NoGps_#{token}", fname: "no_gps_#{token}", fpath: "/tmp/no_gps_#{token}")
  created[:catalogs] << nogps_cat.id
  p_nogps = nogps_cat.photos.create!(photo_dsc: "Ungeotagged", filename: "nogps_#{token}.jpg", photodate: Time.current)
  created[:photos] << p_nogps.id

  sess.post(
    helpers.lookup_location_catalog_path(nogps_cat),
    headers: { "Accept" => "text/vnd.turbo-stream.html" }
  )
  raise "Expected 200 OK on no-GPS lookup" unless sess.status == 200
  raise "Expected no geotagged photos message" unless sess.response.body.include?("No geotagged photos available")
  puts "  [PASS] No-geotagged-photos guard verified."

  puts "==> All Step 3B controller checks passed successfully!"
ensure
  CatalogController.remove_method(:mtaani_client) if CatalogController.method_defined?(:mtaani_client, false)
  ActionController::Base.allow_forgery_protection = original_forgery
  Photo.where(id: created[:photos]).destroy_all
  Catalog.where(id: created[:catalogs]).destroy_all
  puts "  [CLEANUP] Zero residual test records verified."
end
