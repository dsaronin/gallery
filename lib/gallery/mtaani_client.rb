# frozen_string_literal: true

# Gallery:
# Copyright (c) 2026 David S Anderson, All Rights Reserved
#
# Client: Gallery::MtaaniClient
# Queries the MTAANI LAN reverse-geocoding microservice (GET /locate) and maps
# its JSON contract into Gallery::Environ::LocationInfo and feature names.

require "json"
require "net/http"
require "uri"

module Gallery
  class MtaaniClient
    LookupResult = Data.define(:matched, :cached, :location, :features, :error) do
      def matched?
        matched == true
      end

      def error?
        !error.nil?
      end
    end

    def initialize(base_url: nil, open_timeout: nil, read_timeout: nil, http_getter: nil)
      env = ::Gallery::Environ.instance
      @base_url     = (base_url || env.mtaani_locate_url).to_s
      @open_timeout = open_timeout || ::Gallery::Environ::MTAANI_OPEN_TIMEOUT_SEC
      @read_timeout = read_timeout || ::Gallery::Environ::MTAANI_READ_TIMEOUT_SEC
      @http_getter  = http_getter || method(:default_http_get)
    end

    def locate(latitude:, longitude:, max_features: ::Gallery::Environ::MTAANI_MAX_FEATURES)
      return error_result("Missing latitude or longitude.") if latitude.nil? || longitude.nil?

      uri      = build_locate_uri(latitude, longitude, max_features)
      ::Gallery::Environ.log_info("MTAANI lookup request: #{uri}")
      response = @http_getter.call(uri)
      parse_http_response(response)
    rescue StandardError => e
      ::Gallery::Environ.log_warn("MTAANI lookup failed (#{e.class}): #{e.message}")
      error_result("MTAANI unreachable: #{e.message}")
    end

    private

    def build_locate_uri(latitude, longitude, max_features)
      uri = URI.parse(@base_url)
      query_params = URI.decode_www_form(uri.query.to_s).to_h
      query_params["lat"]          = latitude.to_s
      query_params["lon"]          = longitude.to_s
      query_params["format"]       = ::Gallery::Environ::MTAANI_LOCATE_FORMAT
      query_params["max_features"] = max_features.to_s
      uri.query = URI.encode_www_form(query_params)
      uri
    end

    def default_http_get(uri)
      Net::HTTP.start(
        uri.host,
        uri.port,
        use_ssl:      uri.scheme == "https",
        open_timeout: @open_timeout,
        read_timeout: @read_timeout
      ) do |http|
        http.request(Net::HTTP::Get.new(uri))
      end
    end

    def parse_http_response(response)
      code = response.code.to_i
      ::Gallery::Environ.log_info("MTAANI lookup response (HTTP #{code}): #{response.body}")
      return error_result("MTAANI returned HTTP #{code}.") unless code == 200

      build_lookup_result(JSON.parse(response.body))
    rescue JSON::ParserError => e
      error_result("Invalid JSON from MTAANI: #{e.message}")
    end

    def build_lookup_result(payload)
      unless payload["matched"] == true
        return LookupResult.new(
          matched:  false,
          cached:   payload["cached"] == true,
          location: ::Gallery::Environ::LocationInfo.new,
          features: [],
          error:    nil
        )
      end

      loc_data      = payload["location"] || {}
      feature_names = extract_feature_names(loc_data["features"])

      location = ::Gallery::Environ::LocationInfo.new(
        local:   first_present_string(loc_data["local"]),
        region:  first_present_string(loc_data["region"]),
        nation:  first_present_string(loc_data["nation"]),
        feature: feature_names.first
      )

      LookupResult.new(
        matched:  true,
        cached:   payload["cached"] == true,
        location: location,
        features: feature_names,
        error:    nil
      )
    end

    def first_present_string(values)
      Array(values).each do |val|
        str = val.to_s.strip
        return str unless str.empty?
      end
      nil
    end

    def extract_feature_names(raw_features)
      Array(raw_features).filter_map do |item|
        str = item.to_s.strip
        str.empty? ? nil : str
      end.uniq
    end

    def error_result(message)
      LookupResult.new(
        matched:  false,
        cached:   false,
        location: ::Gallery::Environ::LocationInfo.new,
        features: [],
        error:    message
      )
    end
  end
end
