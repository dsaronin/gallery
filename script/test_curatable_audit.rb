# frozen_string_literal: true

require_relative '../config/environment'

puts "\n=== RUNNING CURATABLE AUDIT & INGESTION TESTS ==="

token = Gallery::Environ.generate_token(8)
created_ids = { catalog: nil, photos: [], portfolio: nil }

begin
  catalog = Catalog.create!(
    name:  "Audit Test Catalog #{token}",
    fname: "audit_test_#{token}",
    fpath: "/tmp/audit_test_#{token}"
  )
  created_ids[:catalog] = catalog.id

  [3, 3, 4, 4].each_with_index do |stars, idx|
    photo = catalog.photos.create!(
      photo_dsc: "Audit Shot #{idx + 1}",
      filename:  "audit_test_#{token}_#{idx + 1}.jpg",
      photodate: Time.current,
      stars:     stars
    )
    created_ids[:photos] << photo.id
  end

  portfolio = Portfolio.create!(
    name:   "Audit Test Portfolio #{token}",
    title:  "Audit Test Portfolio #{token}",
    status: :draft
  )
  created_ids[:portfolio] = portfolio.id

  # 1. Ingest batch 1 (scoped to test catalog: 4 photos with >= 3 stars)
  criteria_1 = Gallery::CurationCriteria.new(catalog_ids: [catalog.id], min_stars: 3)
  added_1 = portfolio.curate_photos!(criteria_1, limit: 5)
  portfolio.reload

  if portfolio.curation_criteria.is_a?(Array) && portfolio.curation_criteria.size == 1 && added_1 == 4
    puts " [PASS] Ingestion 1 appended first criteria snapshot (Items added: #{added_1})"
  else
    raise "Ingestion 1 failed: added=#{added_1}, criteria=#{portfolio.curation_criteria.inspect}"
  end

  # 2. Ingest batch 2 (cumulative append, 0 new photos since >= 4 stars already ingested)
  criteria_2 = Gallery::CurationCriteria.new(catalog_ids: [catalog.id], min_stars: 4)
  added_2 = portfolio.curate_photos!(criteria_2, limit: 5)
  portfolio.reload

  if portfolio.curation_criteria.is_a?(Array) &&
     portfolio.curation_criteria.size == 2 &&
     portfolio.curation_criteria[0].min_stars == 3 &&
     portfolio.curation_criteria[1].min_stars == 4
    puts " [PASS] Ingestion 2 appended second criteria snapshot (Items added: #{added_2})"
  else
    raise "Ingestion 2 failed: criteria=#{portfolio.curation_criteria.inspect}"
  end

  puts "\nALL CURATABLE AUDIT TESTS PASSED.\n\n"
ensure
  if created_ids[:portfolio]
    PortfolioItem.where(portfolio_id: created_ids[:portfolio]).destroy_all
    Portfolio.where(id: created_ids[:portfolio]).destroy_all
  end
  Photo.where(id: created_ids[:photos]).destroy_all
  Catalog.where(id: created_ids[:catalog]).destroy_all
  puts " [PASS] Test cleanup complete"
end
