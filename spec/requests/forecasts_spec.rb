# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Forecasts", type: :request do
  let(:address) { "1600 Pennsylvania Ave, Washington DC" }

  let(:forecast) do
    Forecast.new(
      location: Forecast::LocationData.new(
        city: "Washington", state: "DC", zip_code: "20500", country: "US"
      ),
      current: Forecast::CurrentWeather.new(
        temp_f: 72.0, temp_c: 22.2, condition_text: "Partly cloudy",
        condition_icon: "https://cdn.weatherapi.com/weather/64x64/day/116.png",
        feels_like_f: 72.0, feels_like_c: 22.2, humidity: 55, wind_mph: 8.1
      ),
      daily_forecasts: [
        Forecast::DailyForecast.new(
          date: Date.new(2026, 4, 14), high_f: 78.0, low_f: 58.0,
          condition_text: "Partly cloudy",
          condition_icon: "https://cdn.weatherapi.com/weather/64x64/day/116.png",
          chance_of_rain: 10
        )
      ]
    )
  end

  describe "GET / (root)" do
    it "renders the search form" do
      get root_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Enter an address")
      expect(response.body).to include("Get Forecast")
    end
  end

  describe "GET /forecasts?address=..." do
    context "with a valid address" do
      before do
        allow(ForecastLookupService).to receive(:call).with(address).and_return(forecast)
      end

      it "returns 200 and displays current temperature" do
        get forecasts_path, params: { address: address }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("72.0")
        expect(response.body).to include("Partly cloudy")
      end

      it "displays the location name and zip code" do
        get forecasts_path, params: { address: address }

        expect(response.body).to include("Washington")
        expect(response.body).to include("DC")
        expect(response.body).to include("20500")
      end

      it "displays daily forecast data" do
        get forecasts_path, params: { address: address }

        expect(response.body).to include("78.0")
        expect(response.body).to include("58.0")
      end

      it "shows 'Live' indicator for fresh results" do
        get forecasts_path, params: { address: address }
        expect(response.body).to include("Live")
      end
    end

    context "with a cached result" do
      let(:cached_forecast) do
        forecast.tap do |f|
          f.cached = true
          f.cached_at = 5.minutes.ago
        end
      end

      before do
        allow(ForecastLookupService).to receive(:call).with(address).and_return(cached_forecast)
      end

      it "shows 'Cached' indicator" do
        get forecasts_path, params: { address: address }
        expect(response.body).to include("Cached")
      end
    end

    context "when the address cannot be geocoded" do
      before do
        allow(ForecastLookupService).to receive(:call)
          .and_raise(GeocodingService::ResolutionError, "Could not resolve address")
      end

      it "displays an error message to the user" do
        get forecasts_path, params: { address: "xyznotreal" }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("couldn&#39;t find that address")
      end
    end

    context "when the weather API fails" do
      before do
        allow(ForecastLookupService).to receive(:call)
          .and_raise(WeatherService::ApiError, "API down")
      end

      it "displays a weather error message" do
        get forecasts_path, params: { address: address }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Unable to retrieve weather data")
      end
    end

    context "when an unexpected error occurs" do
      before do
        allow(ForecastLookupService).to receive(:call)
          .and_raise(StandardError, "something broke")
      end

      it "displays a generic error message" do
        get forecasts_path, params: { address: address }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("unexpected error")
      end
    end

    context "without an address parameter" do
      it "renders the empty search form without errors" do
        get forecasts_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Enter an address")
        expect(response.body).not_to include("error")
      end
    end
  end
end
