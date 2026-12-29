# frozen_string_literal: true
# script/test_catalog_refresh.rb
# Run via: bin/rails runner script/test_catalog_refresh.rb [optional_path_to_sample.jpg]

require "tmpdir"
require "fileutils"
require "securerandom"

puts "=== Testing CatalogController#refresh Incremental Ingestion ==="

helpers = Rails.application.routes.url_helpers
loadphotos_url = helpers.catalog_loadphotos_path

sample_jpg = ARGV[0].presence || begin
  env = Gallery::Environ.instance
  Dir.glob(File.join(env.target_pictures_path, "**", env.photo_source, "**", "*.{jpg,JPG,jpeg,JPEG}")).first
end

raise "No sample JPEG found. Pass a path via: bin/rails runner script/test_catalog_refresh.rb /path/to/photo.jpg" unless sample_jpg && File.file?(sample_jpg)
puts "Using sample JPEG fixture: #{sample_jpg}"

def new_session
  sess = ActionDispatch::Integration::Session.new(Rails.application)
  sess.host = "localhost"
  sess
end

orig_forgery_setting = ActionController::Base.allow_forgery_protection
orig_photo_path      = Rails.configuration.photo_path
orig_photo_base      = Rails.configuration.photo_base
orig_photo_source    = Rails.configuration.photo_source
orig_photo_dotfile   = Rails.configuration.photo_dotfile

tmpdir = Dir.mktmpdir("gallery_catalog_refresh_test_")
created_catalog_ids = []

ActionController::Base.allow_forgery_protection = false

begin
  Rails.configuration.photo_path    = tmpdir
  Rails.configuration.photo_base    = "Pictures"
  Rails.configuration.photo_source  = "darktable_exported"
  Rails.configuration.photo_dotfile = ".gallery"

  # 1. Seed catalog with 1 photo via loadphotos
  cat_fname = "TestRefresh_#{SecureRandom.hex(3)}"
  cat_base  = File.join(tmpdir, "Pictures", cat_fname, "darktable_exported")
  FileUtils.mkdir_p(cat_base)
  FileUtils.cp(sample_jpg, File.join(cat_base, "DSC_1001.jpg"))

  sess = new_session
  sess.post(loadphotos_url, params: { catalog: cat_fname, name: "Refresh Test" })
  raise "Expected 302 from loadphotos, got #{sess.status}" unless sess.status == 302

  catalog = Catalog.find_by!(fname: cat_fname)
  created_catalog_ids << catalog.id
  photo1 = catalog.photos.find_by!(photo_dsc: "DSC_1001")
  photo1.update!(stars: 4, notes: "Keep me intact")
  puts "1. Initial seed (1 photo) passed."

  # 1b. Show view renders Refresh form targeting POST /catalog/:id/refresh
  refresh_url = helpers.refresh_catalog_path(catalog)
  sess_show = new_session
  sess_show.get(helpers.catalog_path(catalog))
  raise "Expected 200 on catalog#show, got #{sess_show.status}" unless sess_show.status == 200
  raise "Expected Refresh form action #{refresh_url} in catalog#show HTML" unless sess_show.response.body.include?(refresh_url)
  puts "1b. Catalog#show renders Refresh form."

  # 2. Incremental add: copy 2 new JPEGs and refresh
  FileUtils.cp(sample_jpg, File.join(cat_base, "DSC_1002.jpg"))
  FileUtils.cp(sample_jpg, File.join(cat_base, "DSC_1003.jpg"))

  refresh_url = helpers.refresh_catalog_path(catalog)
  sess2 = new_session
  sess2.post(refresh_url)
  raise "Expected 302 from refresh, got #{sess2.status}" unless sess2.status == 302
  raise "Expected notice '2 added.', got #{sess2.flash[:notice].inspect}" unless sess2.flash[:notice] == "2 added."
  raise "Expected 3 total photos, got #{catalog.photos.count}" unless catalog.photos.count == 3
  puts "2. Incremental add (2 new photos) passed."

  # 3. Idempotency: repeat refresh with no new files
  sess3 = new_session
  sess3.post(refresh_url)
  raise "Expected 302 on idempotent refresh, got #{sess3.status}" unless sess3.status == 302
  raise "Expected notice 'No new photos.', got #{sess3.flash[:notice].inspect}" unless sess3.flash[:notice] == "No new photos."
  raise "Expected count to stay 3, got #{catalog.photos.count}" unless catalog.photos.count == 3
  puts "3. Idempotency (no duplicates) passed."

  # 4. Existing metadata preserved
  photo1.reload
  raise "Expected stars=4 preserved, got #{photo1.stars}" unless photo1.stars == 4
  raise "Expected notes preserved, got #{photo1.notes.inspect}" unless photo1.notes == "Keep me intact"
  puts "4. Existing photo metadata preserved."

  # 5. Dotfile warning propagation on invalid/missing target
  File.write(File.join(cat_base, ".gallery"), "missing_dir\n")
  sess5 = new_session
  sess5.post(refresh_url)
  raise "Expected 302 with dotfile warning, got #{sess5.status}" unless sess5.status == 302
  raise "Expected dotfile warning in alert, got #{sess5.flash[:alert].inspect}" unless sess5.flash[:alert].to_s.include?("Ignored missing .gallery target")
  raise "Expected notice 'No new photos.', got #{sess5.flash[:notice].inspect}" unless sess5.flash[:notice] == "No new photos."
  puts "5. Dotfile warning propagation passed."

  # 6. Missing/unmounted directory abort
  FileUtils.rm_rf(cat_base)
  sess6 = new_session
  sess6.post(refresh_url)
  raise "Expected 302 on missing dir abort, got #{sess6.status}" unless sess6.status == 302
  raise "Expected abort alert, got #{sess6.flash[:alert].inspect}" unless sess6.flash[:alert].to_s.include?("Refresh aborted: directory not found.")
  raise "Expected existing 3 photos preserved, got #{catalog.photos.count}" unless catalog.photos.count == 3
  puts "6. Missing directory abort preserved existing records."

ensure
  Catalog.where(id: created_catalog_ids).destroy_all if created_catalog_ids.any?
  Rails.configuration.photo_path    = orig_photo_path
  Rails.configuration.photo_base    = orig_photo_base
  Rails.configuration.photo_source  = orig_photo_source
  Rails.configuration.photo_dotfile = orig_photo_dotfile
  ActionController::Base.allow_forgery_protection = orig_forgery_setting
  FileUtils.rm_rf(tmpdir) if tmpdir && Dir.exist?(tmpdir)
end

puts "=== All CatalogController#refresh Tests Passed ==="
