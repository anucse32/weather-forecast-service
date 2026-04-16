# frozen_string_literal: true

# WeatherService fetches current conditions and extended forecast data from
# WeatherAPI.com and maps the JSON response into domain objects (Forecast,
# CurrentWeather, DailyForecast). It acts as an Adapter, isolating the
# external API format from the rest of the application.
#
# == Usage
#   forecast = WeatherService.call(query: "20500")
#   forecast.current.temp_f  # => 72.0
#   forecast.daily_forecasts # => [DailyForecast, ...]
#
# == Configuration
#   Requires ENV["WEATHER_API_KEY"] to be set.
#
# == Error Handling
#   Raises WeatherService::ApiError for API errors, timeouts, and connection failures.
class WeatherService
  # Raised when the WeatherAPI.com API returns an error.
  class ApiError < StandardError; end

  BASE_URL = "https://api.weatherapi.com"
  FORECAST_ENDPOINT = "/v1/forecast.json"
  # Using 3 days forecast as a default as WeatherAPI.com only allows 3 days forecast for free tier.
  # If using a paid tier, the forecast days can be increased to 10 days.
  FORECAST_DAYS = 3

  def self.call(query:, location_data: nil)
    new(query: query, location_data: location_data).call
  end

  def initialize(query:, location_data: nil)
    @query = query
    @location_data = location_data
  end

  def call
    response = fetch_forecast
    body = parse_response(response)
    build_forecast(body)
  end

  private

  def api_key
    ENV.fetch("WEATHER_API_KEY") do
      raise ApiError, "WEATHER_API_KEY environment variable is not set"
    end
  end

  def connection
    @connection ||= Faraday.new(url: BASE_URL) do |conn|
      conn.options.timeout = 5
      conn.options.open_timeout = 5
      conn.adapter Faraday.default_adapter
    end
  end

  def fetch_forecast
    connection.get(FORECAST_ENDPOINT, {
      key: api_key,
      q: @query,
      days: FORECAST_DAYS,
      aqi: "no"
    })
  rescue Faraday::TimeoutError
    raise ApiError, "Weather API request timed out"
  rescue Faraday::ConnectionFailed
    raise ApiError, "Could not connect to Weather API"
  rescue Faraday::Error => e
    raise ApiError, "Weather API request failed: #{e.message}"
  end

  def parse_response(response)
    body = JSON.parse(response.body)

    unless response.success?
      error_message = body.dig("error", "message") || "Unknown API error"
      raise ApiError, "Weather API error: #{error_message}"
    end

    body
  rescue JSON::ParserError
    raise ApiError, "Invalid response from Weather API"
  end

  def build_forecast(body)
    Forecast.new(
      location: build_location(body["location"]),
      current: build_current_weather(body["current"]),
      daily_forecasts: build_daily_forecasts(body.dig("forecast", "forecastday"))
    )
  end

  def build_location(data)
    return @location_data if @location_data.is_a?(Forecast::LocationData)

    Forecast::LocationData.new(
      city: data["name"],
      state: data["region"],
      zip_code: nil,
      country: data["country"]
    )
  end

  def build_current_weather(data)
    Forecast::CurrentWeather.new(
      temp_f: data["temp_f"],
      temp_c: data["temp_c"],
      condition_text: data.dig("condition", "text"),
      condition_icon: normalize_icon_url(data.dig("condition", "icon")),
      feels_like_f: data["feelslike_f"],
      feels_like_c: data["feelslike_c"],
      humidity: data["humidity"],
      wind_mph: data["wind_mph"]
    )
  end

  def build_daily_forecasts(days)
    return [] if days.nil?

    days.map do |day_data|
      day = day_data["day"]
      Forecast::DailyForecast.new(
        date: Date.parse(day_data["date"]),
        high_f: day["maxtemp_f"],
        low_f: day["mintemp_f"],
        condition_text: day.dig("condition", "text"),
        condition_icon: normalize_icon_url(day.dig("condition", "icon")),
        chance_of_rain: day["daily_chance_of_rain"]
      )
    end
  end

  # WeatherAPI.com sometimes returns protocol-relative URLs (//cdn.weatherapi.com/...).
  def normalize_icon_url(url)
    return nil if url.blank?

    url.start_with?("//") ? "https:#{url}" : url
  end
end
