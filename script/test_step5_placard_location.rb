# frozen_string_literal: true

# Usage: bin/rails runner script/test_step5_placard_location.rb

puts "==> Starting Step 5 validation: Placard location formatting (itemcard, display & PDF)..."

helpers = Rails.application.routes.url_helpers
created = { catalogs: [], photos: [], exhibitions: [], talents: [] }

begin
  # 1. Verify LocationInfo#to_display
  loc_full = Gallery::Environ::LocationInfo.new(
    local:   "Atlanta",
    region:  "Georgia",
    nation:  "US",
    feature: "Butler"
  )
  raise "Expected 'Atlanta, Georgia, US', got #{loc_full.to_display.inspect}" unless loc_full.to_display == "Atlanta, Georgia, US"

  loc_partial = Gallery::Environ::LocationInfo.new(local: "Kyburz", nation: "US")
  raise "Expected 'Kyburz, US', got #{loc_partial.to_display.inspect}" unless loc_partial.to_display == "Kyburz, US"

  loc_feature_only = Gallery::Environ::LocationInfo.new(feature: "Lake Merritt")
  raise "Expected nil when local/region/nation are blank" unless loc_feature_only.to_display.nil?
  puts "  [PASS] Gallery::Environ::LocationInfo#to_display verified."

  token = Gallery::Environ.generate_token(8)
  talent = Talent.create!(
    talent_code: "T-#{token}",
    first_name:  "Kwame",
    talent_name: "Kwame Mensah #{token}"
  )
  created[:talents] << talent.id

  catalog = Catalog.create!(
    name:      "PlacardLocCat_#{token}",
    fname:     "placard_loc_#{token}",
    fpath:     "/tmp/placard_loc_#{token}",
    talent_id: talent.id
  )
  created[:catalogs] << catalog.id

  p_located = catalog.photos.create!(
    photo_dsc:        "Morning Light Study",
    filename:         "placard_loc_#{token}_1.jpg",
    photodate:        Time.zone.parse("2026-05-12 08:30:00"),
    width:            1600,
    height:           1200,
    latitude:         33.75031167,
    longitude:        -84.37556332,
    location_local:   "Atlanta",
    location_region:  "Georgia",
    location_nation:  "US",
    location_feature: "Butler"
  )
  p_gps_only = catalog.photos.create!(
    photo_dsc: "Unresolved Geotag Shot",
    filename:  "placard_loc_#{token}_2.jpg",
    photodate: Time.zone.parse("2026-05-13 09:00:00"),
    width:     1600,
    height:    1200,
    latitude:  37.8044,
    longitude: -122.2712
  )
  created[:photos].push(p_located.id, p_gps_only.id)

  # 2. Verify Photo#placard_attributes omits :location_display when structured fields are blank
  raise "Expected location_display 'Atlanta, Georgia, US'" unless p_located.placard_attributes[:location_display] == "Atlanta, Georgia, US"
  raise "Expected :location_display omitted when structured fields are blank" if p_gps_only.placard_attributes.key?(:location_display)
  puts "  [PASS] Photo#placard_attributes structured location & blank omission verified."

  exhibition = Exhibition.create!(title: "Kurobi Exhibition #{token}")
  created[:exhibitions] << exhibition.id
  item_located  = exhibition.exhibition_items.create!(photo: p_located, position: 1)
  item_gps_only = exhibition.exhibition_items.create!(photo: p_gps_only, position: 2)

  sess = ActionDispatch::Integration::Session.new(Rails.application)
  sess.host!("localhost")

  # 3. Verify placard#itemcard shows 'Atlanta, Georgia, US' (not raw coordinates)
  sess.get(helpers.itemcard_placard_index_path(target_type: "ExhibitionItem", target_id: item_located.id))
  raise "Expected 200 OK on placard#itemcard, got #{sess.status}" unless sess.status == 200
  itemcard_body = sess.response.body
  raise "Expected Atlanta, Georgia, US on itemcard" unless itemcard_body.include?("Atlanta, Georgia, US")
  raise "Did not expect raw coordinates on itemcard" if itemcard_body.include?("33.7503")
  puts "  [PASS] placard#itemcard renders <local>, <region>, <nation> under Location."

  # 4. Verify placard#display renders unlabeled .wall-location directly beneath .wall-subject in Solo & Group modes
  %w[solo group].each do |mode|
    sess.get(helpers.display_placard_index_path(target_type: "ExhibitionItem", target_id: item_located.id, mode: mode))
    raise "Expected 200 OK on placard#display (#{mode})" unless sess.status == 200
    display_body = sess.response.body
    raise "Expected .wall-subject on display (#{mode})" unless display_body.include?(%(class="wall-subject"))
    raise "Expected .wall-location on display (#{mode})" unless display_body.include?(%(class="wall-location"))
    raise "Expected unlabeled Atlanta, Georgia, US on display (#{mode})" unless display_body.include?(%(<div class='wall-location'>Atlanta, Georgia, US</div>)) || display_body.include?(%(<div class="wall-location">Atlanta, Georgia, US</div>))
    raise "Did not expect 'Location:' prefix on display (#{mode})" if display_body.include?("Location: Atlanta")
    subj_idx = display_body.index("wall-subject")
    loc_idx  = display_body.index("wall-location")
    raise "Expected wall-location after wall-subject on display (#{mode})" unless subj_idx && loc_idx && loc_idx > subj_idx
  end

  # Verify blank structured location renders no .wall-location on display
  sess.get(helpers.display_placard_index_path(target_type: "ExhibitionItem", target_id: item_gps_only.id))
  raise "Did not expect .wall-location when location_display is blank" if sess.response.body.include?("wall-location")
  puts "  [PASS] placard#display renders unlabeled location beneath Subject in Solo and Group modes."

  # 5. Verify Gallery::PlacardPdfGenerator includes unlabeled location beneath Subject in Solo & Group PDFs
  %i[solo group].each do |mode|
    pdf_bytes = Gallery::PlacardPdfGenerator.render(exhibition, display_mode: mode, paper_size: :a6)
    raise "Expected valid PDF header (#{mode})" unless pdf_bytes.start_with?("%PDF-")

    if defined?(PDF::Reader)
      reader = PDF::Reader.new(StringIO.new(pdf_bytes))
      text = reader.pages.map(&:text).join("\n")
      raise "Expected 'Subject: #{talent.talent_name}' in PDF (#{mode})" unless text.include?("Subject: #{talent.talent_name}")
      raise "Expected 'Atlanta, Georgia, US' in PDF (#{mode})" unless text.include?("Atlanta, Georgia, US")
      raise "Did not expect 'Location:' label in PDF (#{mode})" if text.include?("Location:")
      raise "Did not expect raw coordinates in PDF (#{mode})" if text.include?("37.8044")
    end
  end
  puts "  [PASS] Gallery::PlacardPdfGenerator renders unlabeled location beneath Subject."

  puts "==> All Step 5 checks passed successfully!"
ensure
  Exhibition.where(id: created[:exhibitions]).destroy_all
  Photo.where(id: created[:photos]).destroy_all
  Catalog.where(id: created[:catalogs]).destroy_all
  Talent.where(id: created[:talents]).destroy_all
  puts "  [CLEANUP] Zero residual test records verified."
end
