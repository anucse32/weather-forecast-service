# frozen_string_literal: true

require "rails_helper"

RSpec.describe ForecastLookupService do
  let(:address) { "1600 Pennsylvania Ave, Washington DC" }

  let(:geocoded_result) do
    GeocodingService::Result.new(
      zip_code: "20500",
      city: "Washington",
      state: "DC",
      country: "US",
      latitude: 38.8977,
      longitude: -77.0365
    )
  end

  let(:forecast) do
    Forecast.new(
      location: Forecast::LocationData.new(
        city: "Washington", state: "DC", zip_code: "20500", country: "US"
      ),
      current: Forecast::CurrentWeather.new(
        temp_f: 72.0, temp_c: 22.2, condition_text: "Sunny",
        condition_icon: "https://cdn.weatherapi.com/icon.png",
        feels_like_f: 72.0, feels_like_c: 22.2, humidity: 55, wind_mph: 8.1
      ),
      daily_forecasts: []
    )
  end

  before do
    # Use memory_store for caching tests (test env defaults to null_store)
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    allow(GeocodingService).to receive(:call).with(address).and_return(geocoded_result)
    allow(WeatherService).to receive(:call).and_return(forecast)
  end

  describe ".call" do
    context "on a cache miss" do
      it "geocodes the address, fetches weather, and returns a fresh forecast" do
        result = described_class.call(address)

        expect(GeocodingService).to have_received(:call).with(address)
        expect(WeatherService).to have_received(:call).with(
          query: "20500",
          location_data: an_instance_of(Forecast::LocationData)
        )
        expect(result).to be_a(Forecast)
        expect(result.cached?).to be false
      end

      it "writes the forecast to cache with the zip-code key" do
        described_class.call(address)

        cached = Rails.cache.read("forecast:20500")
        expect(cached).to be_a(Forecast)
      end

      it "stamps cached_at with the current time at write" do
        result = described_class.call(address)

        expect(result.cached_at).to be_within(2.seconds).of(Time.current)
      end
    end

    context "on a cache hit" do
      let(:original_cache_time) { 10.minutes.ago }

      before do
        forecast.cached_at = original_cache_time
        Rails.cache.write("forecast:20500", forecast, expires_in: 30.minutes)
      end

      it "returns the cached forecast without calling WeatherService" do
        result = described_class.call(address)

        expect(WeatherService).not_to have_received(:call)
        expect(result.cached?).to be true
      end

      it "preserves the original cached_at timestamp from the cache write" do
        result = described_class.call(address)

        expect(result.cached_at).to be_within(1.second).of(original_cache_time)
      end
    end

    context "when geocoded result has no zip code" do
      let(:geocoded_no_zip) do
        GeocodingService::Result.new(
          zip_code: nil,
          city: "SomePlace",
          state: "SP",
          country: "US",
          latitude: 40.12345,
          longitude: -74.98765
        )
      end

      before do
        allow(GeocodingService).to receive(:call).with(address).and_return(geocoded_no_zip)
      end

      it "falls back to coordinate-based cache key" do
        described_class.call(address)

        # Coordinates rounded to 2 decimal places
        cached = Rails.cache.read("forecast:40.12,-74.99")
        expect(cached).to be_a(Forecast)
      end

      it "uses lat,lon as the weather query" do
        described_class.call(address)

        expect(WeatherService).to have_received(:call).with(
          query: "40.12345,-74.98765",
          location_data: an_instance_of(Forecast::LocationData)
        )
      end
    end

    context "when geocoding fails" do
      before do
        allow(GeocodingService).to receive(:call)
          .and_raise(GeocodingService::ResolutionError, "Could not resolve")
      end

      it "propagates the GeocodingService::ResolutionError" do
        expect { described_class.call(address) }
          .to raise_error(GeocodingService::ResolutionError)
      end
    end

    context "when weather API fails" do
      before do
        allow(WeatherService).to receive(:call)
          .and_raise(WeatherService::ApiError, "API down")
      end

      it "propagates the WeatherService::ApiError" do
        expect { described_class.call(address) }
          .to raise_error(WeatherService::ApiError)
      end
    end
  end
end
