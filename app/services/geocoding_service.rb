# frozen_string_literal: true

# GeocodingService resolves a free-form address string into structured location
# data, most importantly the postal (zip) code used as the cache key for forecasts.
#
# Uses WeatherAPI.com's search endpoint for location resolution, ensuring
# consistent behavior with the weather data provider. Zip codes are extracted
# from the original user input via pattern matching, since the search API
# does not return postal codes.
#
# == Usage
#   result = GeocodingService.call("1600 Pennsylvania Ave, Washington DC 20500")
#   result.zip_code  # => "20500"
#   result.city       # => "Washington"
#
# == Configuration
#   Requires ENV["WEATHER_API_KEY"] to be set (same key used by WeatherService).
#
# == Error Handling
#   Raises GeocodingService::ResolutionError when the address cannot be geocoded.
class GeocodingService
  # Raised when an address cannot be resolved to a location.
  class ResolutionError < StandardError; end

  # Encapsulates the structured result of a geocoding lookup.
  Result = Struct.new(:zip_code, :city, :state, :country, :latitude, :longitude, keyword_init: true)

  BASE_URL = "https://api.weatherapi.com"
  SEARCH_ENDPOINT = "/v1/search.json"

  def self.call(address)
    new(address).call
  end

  def initialize(address)
    @address = address.to_s.strip
  end

  def call
    validate_input!
    location = search_location
    build_result(location)
  end

  private

  def validate_input!
    raise ResolutionError, "Address cannot be blank" if @address.empty?
  end

  def api_key
    ENV.fetch("WEATHER_API_KEY") do
      raise ResolutionError, "WEATHER_API_KEY environment variable is not set"
    end
  end

  def connection
    @connection ||= Faraday.new(url: BASE_URL) do |conn|
      conn.options.timeout = 5
      conn.options.open_timeout = 5
      conn.adapter Faraday.default_adapter
    end
  end

  # Calls WeatherAPI.com search to resolve the address to a location.
  # Returns the first matching result hash from the API response.
  def search_location
    response = connection.get(SEARCH_ENDPOINT, { key: api_key, q: @address })
    results = JSON.parse(response.body)

    if results.is_a?(Hash) && results["error"]
      raise ResolutionError, "Could not resolve address: #{@address}"
    end

    raise ResolutionError, "Could not resolve address: #{@address}" if results.empty?

    results.first
  rescue Faraday::TimeoutError
    raise ResolutionError, "Geocoding request timed out"
  rescue Faraday::ConnectionFailed
    raise ResolutionError, "Could not connect to geocoding service"
  rescue Faraday::Error => e
    raise ResolutionError, "Geocoding request failed: #{e.message}"
  rescue JSON::ParserError
    raise ResolutionError, "Invalid response from geocoding service"
  end

  # Maps the WeatherAPI.com search result to our internal Result struct.
  def build_result(location)
    Result.new(
      zip_code:  extract_zip_code_from_input,
      city:      location["name"],
      state:     location["region"],
      country:   location["country"],
      latitude:  location["lat"],
      longitude: location["lon"]
    )
  end

  # Extracts a US zip code (5 digits, optional +4) from the original user input.
  US_ZIP_PATTERN = /\b(\d{5})(?:-\d{4})?\b/

  def extract_zip_code_from_input
    matches = @address.scan(US_ZIP_PATTERN)
    # Last match would be the zip code. This way, we avoid capturing house numbers.
    matches.last&.first
  end
end
