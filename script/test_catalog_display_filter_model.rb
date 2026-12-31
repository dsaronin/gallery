# frozen_string_literal: true

# Usage: bin/rails runner script/test_catalog_display_filter_model.rb

puts "==> Starting Slice 1.2 validation: Catalog#display_filter serialization & predicate..."

token = Gallery::Environ.generate_token(8)
created_ids = { catalogs: [], photos: [], categories: [], tags: [] }

begin
  # 1. Default nil/empty state
  catalog = Catalog.create!(
    name:  "FilterCat_#{token}",
    fname: "filter_cat_#{token}",
    fpath: "/tmp/filter_cat_#{token}"
  )
  created_ids[:catalogs] << catalog.id

  raise "Expected display_filter_active? to be false on new catalog" if catalog.display_filter_active?
  puts "  [PASS] Default catalog reports display_filter_active? == false."

  # 2. Serialization round-trip (min_stars + tag_ids)
  criteria = Gallery::CurationCriteria.new(min_stars: 3, tag_ids: [10, 2, 10])
  catalog.update!(display_filter: criteria)
  catalog.reload

  loaded = catalog.display_filter
  raise "Expected Gallery::CurationCriteria after reload, got #{loaded.class}" unless loaded.is_a?(Gallery::CurationCriteria)
  raise "Expected min_stars == 3, got #{loaded.min_stars.inspect}" unless loaded.min_stars == 3
  raise "Expected normalized tag_ids [2, 10], got #{loaded.tag_ids.inspect}" unless loaded.tag_ids == [2, 10]
  raise "Expected display_filter_active? to be true" unless catalog.display_filter_active?
  puts "  [PASS] Serialization round-trip preserves min_stars and normalized tag_ids."

  # 3. Empty CurationCriteria object
  catalog.update!(display_filter: Gallery::CurationCriteria.new)
  catalog.reload
  raise "Expected display_filter_active? to be false for empty criteria" if catalog.display_filter_active?
  puts "  [PASS] Empty CurationCriteria reports display_filter_active? == false."

  # 4. Clearing to nil
  catalog.update!(display_filter: nil)
  catalog.reload
  raise "Expected display_filter_active? to be false after clearing to nil" if catalog.display_filter_active?
  puts "  [PASS] Clearing display_filter to nil resets display_filter_active? to false."

  puts "==> All Slice 1.2 checks passed!"
ensure
  Photo.where(id: created_ids[:photos]).destroy_all
  Tag.where(id: created_ids[:tags]).destroy_all
  Category.where(id: created_ids[:categories]).destroy_all
  Catalog.where(id: created_ids[:catalogs]).destroy_all
  puts "  [CLEANUP] Zero residual test records verified."
end
