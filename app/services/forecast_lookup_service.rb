# frozen_string_literal: true

# ForecastLookupService is the Orchestrator that coordinates the full forecast retrieval workflow:
#   1. Geocode the address to extract a zip code (cache key) and coordinates
#   2. Check Rails.cache for an existing forecast keyed by zip code
#   3. On cache miss, fetch fresh data from WeatherAPI.com
#   4. Write the fresh forecast to cache with a 30-minute TTL
#   5. Return the Forecast object with a +cached+ flag for the UI indicator
class ForecastLookupService
  CACHE_TTL = 30.minutes
  CACHE_KEY_PREFIX = "forecast"

  def self.call(address)
    new(address).call
  end

  def initialize(address)
    @address = address
  end

  def call
    geocoded = geocode_address
    cache_key = build_cache_key(geocoded)

    fetch_with_cache(cache_key, geocoded)
  end

  private

  def geocode_address
    GeocodingService.call(@address)
  end

  # Build a deterministic cache key from the zip code when available,
  # falling back to rounded coordinates for locations without postal codes.
  def build_cache_key(geocoded)
    identifier = if geocoded.zip_code.present?
      geocoded.zip_code
    else
      "#{geocoded.latitude.round(2)},#{geocoded.longitude.round(2)}"
    end

    "#{CACHE_KEY_PREFIX}:#{identifier}"
  end

  def fetch_with_cache(cache_key, geocoded)
    cached_forecast = Rails.cache.read(cache_key)

    if cached_forecast
      mark_as_cached(cached_forecast)
    else
      fetch_and_cache(cache_key, geocoded)
    end
  end

  def fetch_and_cache(cache_key, geocoded)
    location_data = build_location_data(geocoded)
    query = geocoded.zip_code.presence || "#{geocoded.latitude},#{geocoded.longitude}"

    forecast = WeatherService.call(query: query, location_data: location_data)

    forecast.location.zip_code ||= geocoded.zip_code
    forecast.cached_at = Time.current

    Rails.cache.write(cache_key, forecast, expires_in: CACHE_TTL)
    forecast
  end

  def mark_as_cached(forecast)
    forecast.cached = true
    forecast
  end

  def build_location_data(geocoded)
    Forecast::LocationData.new(
      city: geocoded.city,
      state: geocoded.state,
      zip_code: geocoded.zip_code,
      country: geocoded.country
    )
  end
end
