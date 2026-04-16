# frozen_string_literal: true

require "rails_helper"

RSpec.describe GeocodingService do
  # This is the actual full search_url: https://api.weatherapi.com/v1/search.json
  let(:search_url) { "#{GeocodingService::BASE_URL}#{GeocodingService::SEARCH_ENDPOINT}" }
  let(:api_key) { "test_api_key_123" }

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("WEATHER_API_KEY").and_return(api_key)
  end

  describe ".call" do
    context "with a valid address that resolves to a location" do
      let(:search_response) do
        [
          {
            "id" => 2_801_268,
            "name" => "Washington",
            "region" => "District of Columbia",
            "country" => "United States of America",
            "lat" => 38.8977,
            "lon" => -77.0365,
            "url" => "washington-district-of-columbia-united-states-of-america"
          }
        ].to_json
      end

      before do
        stub_request(:get, search_url)
          .with(query: { key: api_key, q: "1600 Pennsylvania Ave, Washington DC 20500" })
          .to_return(status: 200, body: search_response, headers: { "Content-Type" => "application/json" })
      end

      it "returns a Result with zip_code extracted from input, plus city, state, and coordinates" do
        result = described_class.call("1600 Pennsylvania Ave, Washington DC 20500")

        expect(result).to be_a(GeocodingService::Result)
        expect(result.zip_code).to eq("20500")
        expect(result.city).to eq("Washington")
        expect(result.state).to eq("District of Columbia")
        expect(result.country).to eq("United States of America")
        expect(result.latitude).to eq(38.8977)
        expect(result.longitude).to eq(-77.0365)
      end
    end

    context "with a zip-code-only query" do
      let(:search_response) do
        [
          {
            "id" => 2_801_268,
            "name" => "Newark",
            "region" => "California",
            "country" => "United States of America",
            "lat" => 37.53,
            "lon" => -122.04,
            "url" => "newark-california-united-states-of-america"
          }
        ].to_json
      end

      before do
        stub_request(:get, search_url)
          .with(query: { key: api_key, q: "94560" })
          .to_return(status: 200, body: search_response, headers: { "Content-Type" => "application/json" })
      end

      it "extracts the zip code and resolves the location" do
        result = described_class.call("94560")

        expect(result.zip_code).to eq("94560")
        expect(result.city).to eq("Newark")
        expect(result.state).to eq("California")
      end
    end

    context "when the input contains no zip code" do
      let(:search_response) do
        [
          {
            "id" => 12_345,
            "name" => "London",
            "region" => "City of London, Greater London",
            "country" => "United Kingdom",
            "lat" => 51.52,
            "lon" => -0.11,
            "url" => "london-city-of-london-greater-london-united-kingdom"
          }
        ].to_json
      end

      before do
        stub_request(:get, search_url)
          .with(query: { key: api_key, q: "London, UK" })
          .to_return(status: 200, body: search_response, headers: { "Content-Type" => "application/json" })
      end

      it "returns a Result with nil zip_code" do
        result = described_class.call("London, UK")

        expect(result.zip_code).to be_nil
        expect(result.city).to eq("London")
        expect(result.latitude).to eq(51.52)
      end
    end

    context "when the address cannot be resolved" do
      before do
        stub_request(:get, search_url)
          .with(query: { key: api_key, q: "xyznotarealplace" })
          .to_return(status: 200, body: "[]", headers: { "Content-Type" => "application/json" })
      end

      it "raises a ResolutionError" do
        expect { described_class.call("xyznotarealplace") }
          .to raise_error(GeocodingService::ResolutionError, /Could not resolve address/)
      end
    end

    context "when a blank address is provided" do
      it "raises a ResolutionError for empty string" do
        expect { described_class.call("") }
          .to raise_error(GeocodingService::ResolutionError, /Address cannot be blank/)
      end

      it "raises a ResolutionError for whitespace-only string" do
        expect { described_class.call("   ") }
          .to raise_error(GeocodingService::ResolutionError, /Address cannot be blank/)
      end
    end

    context "when the API returns an error response" do
      before do
        stub_request(:get, search_url)
          .with(query: hash_including(key: api_key))
          .to_return(
            status: 401,
            body: { "error" => { "code" => 2008, "message" => "API key is invalid." } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "raises a ResolutionError" do
        expect { described_class.call("Newark, CA") }
          .to raise_error(GeocodingService::ResolutionError, /Could not resolve address/)
      end
    end

    context "when the API times out" do
      before do
        stub_request(:get, search_url)
          .with(query: hash_including(key: api_key))
          .to_raise(Faraday::TimeoutError)
      end

      it "raises a ResolutionError for timeout" do
        expect { described_class.call("Newark, CA") }
          .to raise_error(GeocodingService::ResolutionError, /timed out/)
      end
    end

    context "when the connection fails" do
      before do
        stub_request(:get, search_url)
          .with(query: hash_including(key: api_key))
          .to_raise(Faraday::ConnectionFailed.new("Connection refused"))
      end

      it "raises a ResolutionError for connection failure" do
        expect { described_class.call("Newark, CA") }
          .to raise_error(GeocodingService::ResolutionError, /Could not connect/)
      end
    end

    context "when the API returns invalid JSON" do
      before do
        stub_request(:get, search_url)
          .with(query: hash_including(key: api_key))
          .to_return(status: 200, body: "not json at all")
      end

      it "raises a ResolutionError for parse failure" do
        expect { described_class.call("Newark, CA") }
          .to raise_error(GeocodingService::ResolutionError, /Invalid response/)
      end
    end
  end
end
