# frozen_string_literal: true

# Usage: bin/rails runner script/test_mtaani_client.rb

puts "==> Starting Step 2 validation: Gallery::MtaaniClient..."

StubResponse = Struct.new(:code, :body)

# 1. Verify Environ default URL configuration
default_url = Gallery::Environ.instance.mtaani_locate_url
raise "Expected default MTAANI URL http://uwanda:9011/locate, got #{default_url}" unless default_url == "http://uwanda:9011/locate"
puts "  [PASS] Gallery::Environ default mtaani_locate_url verified (#{default_url})."

# 2. Verify matched payload contract (format=short location hash with string arrays)
captured_uri = nil
matched_payload = {
  "matched"   => true,
  "cache_key" => "33.750|-84.376",
  "format"    => "short",
  "location"  => {
    "nation"   => ["US"],
    "region"   => ["Georgia"],
    "admins"   => ["Fulton"],
    "local"    => ["Atlanta"],
    "features" => ["Butler", "Martin", "Martin", "Martin", "Rawson-Washington"]
  }
}.to_json

client = Gallery::MtaaniClient.new(
  base_url: "http://uwanda:9011/locate",
  http_getter: lambda do |uri|
    captured_uri = uri
    StubResponse.new("200", matched_payload)
  end
)

res = client.locate(latitude: 33.75031167, longitude: -84.37556332)
raise "Expected query params in URI" unless captured_uri.query.include?("lat=33.75031167") && captured_uri.query.include?("lon=-84.37556332") && captured_uri.query.include?("format=short")
raise "Expected matched? == true" unless res.matched? && !res.error?
raise "Expected local 'Atlanta'" unless res.location.local == "Atlanta"
raise "Expected region 'Georgia'" unless res.location.region == "Georgia"
raise "Expected nation 'US'" unless res.location.nation == "US"
raise "Expected default feature 'Butler'" unless res.location.feature == "Butler"
raise "Expected deduplicated features array" unless res.features == ["Butler", "Martin", "Rawson-Washington"]
puts "  [PASS] Matched response parsing (LocationInfo + features array) verified."

# 3. Verify unmatched ("matched": false) and error handling
client_unmatched = Gallery::MtaaniClient.new(
  http_getter: ->(_uri) { StubResponse.new("200", { "matched" => false, "cached" => false }.to_json) }
)
res_unmatched = client_unmatched.locate(latitude: 0.0, longitude: -160.0)
raise "Expected matched? == false" if res_unmatched.matched?
raise "Expected error? == false on valid unmatched response" if res_unmatched.error?
raise "Expected blank LocationInfo" unless res_unmatched.location.blank?
raise "Expected empty features array" unless res_unmatched.features == []

client_down = Gallery::MtaaniClient.new(
  http_getter: ->(_uri) { raise Errno::ECONNREFUSED, "Connection refused" }
)
res_down = client_down.locate(latitude: 37.8, longitude: -122.2)
raise "Expected matched? == false on network error" if res_down.matched?
raise "Expected error? == true on network error" unless res_down.error?
raise "Expected descriptive error message" unless res_down.error.include?("MTAANI unreachable")

res_missing = client.locate(latitude: nil, longitude: -122.2)
raise "Expected error on missing coordinates" unless res_missing.error?
puts "  [PASS] Unmatched payload, missing coordinates, and unreachable service guards verified."

# 4. Optional live LAN smoke check against configured MTAANI server
live_res = Gallery::MtaaniClient.new.locate(latitude: 37.8044, longitude: -122.2712)
if live_res.error?
  puts "  [INFO] Live MTAANI LAN check skipped/offline: #{live_res.error}"
else
  puts "  [PASS] Live MTAANI LAN check succeeded: matched=#{live_res.matched?}, local=#{live_res.location.local.inspect}, features=#{live_res.features.inspect}"
end

puts "==> All Step 2 checks passed successfully!"
