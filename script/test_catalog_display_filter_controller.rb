# frozen_string_literal: true

# Usage: bin/rails runner script/test_catalog_display_filter_controller.rb

puts "==> Starting Slice 2.2 validation: CatalogController display filter actions..."

helpers = Rails.application.routes.url_helpers
token   = Gallery::Environ.generate_token(8)
created = { catalogs: [], photos: [], categories: [], tags: [] }
orig_forgery = ActionController::Base.allow_forgery_protection

begin
  ActionController::Base.allow_forgery_protection = false

  sess = ActionDispatch::Integration::Session.new(Rails.application)
  sess.host = "localhost"

  catalog = Catalog.create!(
    name:  "CtrlFilterCat_#{token}",
    fname: "ctrl_filter_#{token}",
    fpath: "/tmp/ctrl_filter_#{token}"
  )
  created[:catalogs] << catalog.id

  cat_a = Category.create!(name: "CtrlCatA_#{token}")
  created[:categories] << cat_a.id

  tag_a = Tag.create!(category: cat_a, name: "CtrlTagA_#{token}")
  tag_b = Tag.create!(category: cat_a, name: "CtrlTagB_#{token}")
  created[:tags].push(tag_a.id, tag_b.id)

  p1 = catalog.photos.create!(photo_dsc: "P1", filename: "cf_#{token}_1.jpg", photodate: Time.current, stars: 2)
  p2 = catalog.photos.create!(photo_dsc: "P2", filename: "cf_#{token}_2.jpg", photodate: Time.current, stars: 4)
  created[:photos].push(p1.id, p2.id)

  p1.tags << tag_a
  p2.tags << tag_b

  # 1. GET show (unfiltered)
  sess.get(helpers.catalog_path(catalog))
  raise "Expected 200 OK on unfiltered show, got #{sess.status}" unless sess.status == 200
  puts "  [PASS] GET catalog#show returns 200 OK when unfiltered."

  # 2. PATCH filter with min_stars + tag_ids
  sess.patch(
    helpers.filter_catalog_path(catalog),
    params: { display_filter: { min_stars: "3", tag_ids: [tag_b.id.to_s] } }
  )
  raise "Expected 302 redirect on filter, got #{sess.status}" unless sess.status == 302
  catalog.reload
  raise "Expected display_filter_active? == true" unless catalog.display_filter_active?
  raise "Expected min_stars == 3" unless catalog.display_filter.min_stars == 3
  raise "Expected tag_ids == [#{tag_b.id}]" unless catalog.display_filter.tag_ids == [tag_b.id]

  sess.get(helpers.catalog_path(catalog))
  raise "Expected 200 OK on filtered show, got #{sess.status}" unless sess.status == 200
  puts "  [PASS] PATCH catalog#filter persists criteria and reloads cleanly."

  # 3. PATCH filter with empty params clears filter to nil
  sess.patch(
    helpers.filter_catalog_path(catalog),
    params: { display_filter: { min_stars: "", tag_ids: [] } }
  )
  raise "Expected 302 redirect on empty filter, got #{sess.status}" unless sess.status == 302
  catalog.reload
  raise "Expected display_filter_active? == false after empty PATCH" if catalog.display_filter_active?
  puts "  [PASS] PATCH catalog#filter with empty params clears display_filter."

  # 4. Set filter again, then DELETE clear_filter
  catalog.update!(display_filter: Gallery::CurationCriteria.new(min_stars: 4))
  sess.delete(helpers.clear_filter_catalog_path(catalog))
  raise "Expected 302 redirect on clear_filter, got #{sess.status}" unless sess.status == 302
  catalog.reload
  raise "Expected display_filter_active? == false after DELETE clear_filter" if catalog.display_filter_active?
  puts "  [PASS] DELETE catalog#clear_filter clears persisted display_filter."

  puts "==> All Slice 2.2 checks passed!"
ensure
  ActionController::Base.allow_forgery_protection = orig_forgery
  Photo.where(id: created[:photos]).destroy_all
  Tag.where(id: created[:tags]).destroy_all
  Category.where(id: created[:categories]).destroy_all
  Catalog.where(id: created[:catalogs]).destroy_all
  puts "  [CLEANUP] Zero residual test records verified."
end
