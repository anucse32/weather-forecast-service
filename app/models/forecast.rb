# frozen_string_literal: true

class Forecast
  # Geographic metadata extracted during geocoding.
  LocationData = Struct.new(:city, :state, :zip_code, :country, keyword_init: true)

  # Real-time weather conditions snapshot.
  CurrentWeather = Struct.new(
    :temp_f, :temp_c, :condition_text, :condition_icon,
    :feels_like_f, :feels_like_c, :humidity, :wind_mph,
    keyword_init: true
  )

  # One day within the extended forecast window.
  DailyForecast = Struct.new(
    :date, :high_f, :low_f, :condition_text,
    :condition_icon, :chance_of_rain,
    keyword_init: true
  )

  attr_reader :location, :current, :daily_forecasts
  attr_accessor :cached, :cached_at

  def initialize(location:, current:, daily_forecasts:, cached: false, cached_at: nil)
    @location        = location
    @current         = current
    @daily_forecasts = daily_forecasts
    @cached          = cached
    @cached_at       = cached_at
  end

  def cached?
    !!cached
  end
end
