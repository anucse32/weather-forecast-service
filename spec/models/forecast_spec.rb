# frozen_string_literal: true

require "rails_helper"

RSpec.describe Forecast do
  let(:location) do
    Forecast::LocationData.new(
      city: "Washington",
      state: "DC",
      zip_code: "20500",
      country: "US"
    )
  end

  let(:current_weather) do
    Forecast::CurrentWeather.new(
      temp_f: 72.0,
      temp_c: 22.2,
      condition_text: "Partly cloudy",
      condition_icon: "https://cdn.weatherapi.com/weather/64x64/day/116.png",
      feels_like_f: 72.0,
      feels_like_c: 22.2,
      humidity: 55,
      wind_mph: 8.1
    )
  end

  let(:daily_forecasts) do
    [
      Forecast::DailyForecast.new(
        date: Date.new(2026, 4, 14),
        high_f: 78.0,
        low_f: 58.0,
        condition_text: "Partly cloudy",
        condition_icon: "https://cdn.weatherapi.com/weather/64x64/day/116.png",
        chance_of_rain: 10
      )
    ]
  end

  subject(:forecast) do
    described_class.new(
      location: location,
      current: current_weather,
      daily_forecasts: daily_forecasts
    )
  end

  describe "#initialize" do
    it "sets location, current, and daily_forecasts" do
      expect(forecast.location).to eq(location)
      expect(forecast.current).to eq(current_weather)
      expect(forecast.daily_forecasts).to eq(daily_forecasts)
    end

    it "defaults cached to false" do
      expect(forecast.cached).to be false
      expect(forecast.cached_at).to be_nil
    end
  end

  describe "#cached?" do
    it "returns false when not cached" do
      expect(forecast.cached?).to be false
    end

    it "returns true when cached is set" do
      forecast.cached = true
      expect(forecast.cached?).to be true
    end
  end

  describe "LocationData" do
    it "stores city, state, zip_code, and country" do
      expect(location.city).to eq("Washington")
      expect(location.state).to eq("DC")
      expect(location.zip_code).to eq("20500")
      expect(location.country).to eq("US")
    end
  end

  describe "CurrentWeather" do
    it "stores all current condition fields" do
      expect(current_weather.temp_f).to eq(72.0)
      expect(current_weather.temp_c).to eq(22.2)
      expect(current_weather.condition_text).to eq("Partly cloudy")
      expect(current_weather.humidity).to eq(55)
      expect(current_weather.wind_mph).to eq(8.1)
      expect(current_weather.feels_like_f).to eq(72.0)
      expect(current_weather.feels_like_c).to eq(22.2)
    end
  end

  describe "DailyForecast" do
    it "stores daily forecast fields" do
      day = daily_forecasts.first
      expect(day.date).to eq(Date.new(2026, 4, 14))
      expect(day.high_f).to eq(78.0)
      expect(day.low_f).to eq(58.0)
      expect(day.chance_of_rain).to eq(10)
    end
  end

  describe "serialization for caching" do
    it "can be marshalled and unmarshalled (required for Rails.cache)" do
      dumped = Marshal.dump(forecast)
      restored = Marshal.load(dumped)

      expect(restored.location.city).to eq("Washington")
      expect(restored.current.temp_f).to eq(72.0)
      expect(restored.daily_forecasts.size).to eq(1)
      expect(restored.cached?).to be false
    end
  end
end
