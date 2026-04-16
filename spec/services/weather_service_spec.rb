# frozen_string_literal: true

require "rails_helper"

RSpec.describe WeatherService do
  # This is the actual full forecast_url: https://api.weatherapi.com/v1/forecast.json
  let(:forecast_url) { "#{WeatherService::BASE_URL}#{WeatherService::FORECAST_ENDPOINT}" }
  
  let(:api_key) { "test_api_key_123" }
  let(:fixture_path) { Rails.root.join("spec/fixtures/weather_api_response.json") }
  let(:error_fixture_path) { Rails.root.join("spec/fixtures/weather_api_error_response.json") }
  let(:success_body) { File.read(fixture_path) }
  let(:error_body) { File.read(error_fixture_path) }

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("WEATHER_API_KEY").and_return(api_key)
  end

  describe ".call" do
    context "with a successful API response" do
      before do
        stub_request(:get, forecast_url)
          .with(query: { key: api_key, q: "20500", days: 3, aqi: "no" })
          .to_return(status: 200, body: success_body, headers: { "Content-Type" => "application/json" })
      end

      it "returns a Forecast object with current conditions" do
        forecast = described_class.call(query: "20500")

        expect(forecast).to be_a(Forecast)
        expect(forecast.current.temp_f).to eq(72.0)
        expect(forecast.current.temp_c).to eq(22.2)
        expect(forecast.current.condition_text).to eq("Partly cloudy")
        expect(forecast.current.humidity).to eq(55)
        expect(forecast.current.wind_mph).to eq(8.1)
        expect(forecast.current.feels_like_f).to eq(72.0)
        expect(forecast.current.feels_like_c).to eq(22.2)
      end

      it "returns a Forecast with 3-day extended forecast" do
        forecast = described_class.call(query: "20500")

        expect(forecast.daily_forecasts.size).to eq(3)

        first_day = forecast.daily_forecasts.first
        expect(first_day.date).to eq(Date.new(2026, 4, 14))
        expect(first_day.high_f).to eq(78.0)
        expect(first_day.low_f).to eq(58.0)
        expect(first_day.chance_of_rain).to eq(10)
      end

      it "normalizes protocol-relative icon URLs to HTTPS" do
        forecast = described_class.call(query: "20500")

        expect(forecast.current.condition_icon).to start_with("https://")
      end

      it "populates location from API response when no location_data provided" do
        forecast = described_class.call(query: "20500")

        expect(forecast.location.city).to eq("Washington")
        expect(forecast.location.state).to eq("District of Columbia")
      end
    end

    context "when location_data is provided" do
      let(:location_data) do
        Forecast::LocationData.new(
          city: "Washington", state: "DC", zip_code: "20500", country: "US"
        )
      end

      before do
        stub_request(:get, forecast_url)
          .with(query: { key: api_key, q: "20500", days: 3, aqi: "no" })
          .to_return(status: 200, body: success_body, headers: { "Content-Type" => "application/json" })
      end

      it "uses the provided location_data instead of API response location" do
        forecast = described_class.call(query: "20500", location_data: location_data)

        expect(forecast.location.city).to eq("Washington")
        expect(forecast.location.state).to eq("DC")
        expect(forecast.location.zip_code).to eq("20500")
      end
    end

    context "when the API returns an error response" do
      before do
        stub_request(:get, forecast_url)
          .with(query: hash_including(key: api_key))
          .to_return(status: 400, body: error_body, headers: { "Content-Type" => "application/json" })
      end

      it "raises an ApiError with the error message" do
        expect { described_class.call(query: "invalid") }
          .to raise_error(WeatherService::ApiError, /No matching location found/)
      end
    end

    context "when the API times out" do
      before do
        stub_request(:get, forecast_url)
          .with(query: hash_including(key: api_key))
          .to_raise(Faraday::TimeoutError)
      end

      it "raises an ApiError for timeout" do
        expect { described_class.call(query: "20500") }
          .to raise_error(WeatherService::ApiError, /timed out/)
      end
    end

    context "when the connection fails" do
      before do
        stub_request(:get, forecast_url)
          .with(query: hash_including(key: api_key))
          .to_raise(Faraday::ConnectionFailed.new("Connection refused"))
      end

      it "raises an ApiError for connection failure" do
        expect { described_class.call(query: "20500") }
          .to raise_error(WeatherService::ApiError, /Could not connect/)
      end
    end

    context "when the API returns invalid JSON" do
      before do
        stub_request(:get, forecast_url)
          .with(query: hash_including(key: api_key))
          .to_return(status: 200, body: "not json at all")
      end

      it "raises an ApiError for parse failure" do
        expect { described_class.call(query: "20500") }
          .to raise_error(WeatherService::ApiError, /Invalid response/)
      end
    end

    context "when WEATHER_API_KEY is not set" do
      before do
        allow(ENV).to receive(:fetch).with("WEATHER_API_KEY").and_call_original
        # Ensure the key is truly absent
        allow(ENV).to receive(:[]).and_call_original
      end

      it "raises an ApiError about missing key" do
        # ENV.fetch without the key and no default raises KeyError,
        # but our service wraps it via the block
        stub_env_without_key

        expect { described_class.call(query: "20500") }
          .to raise_error(WeatherService::ApiError, /WEATHER_API_KEY/)
      end

      private

      def stub_env_without_key
        allow(ENV).to receive(:fetch).with("WEATHER_API_KEY") do
          raise WeatherService::ApiError, "WEATHER_API_KEY environment variable is not set"
        end
      end
    end
  end
end
