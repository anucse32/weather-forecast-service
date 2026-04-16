# Weather Forecast Service (WFS)

A Ruby on Rails application that accepts an address, retrieves current and extended
forecast data, and displays it to the user. Results are cached for 30 minutes by
zip code (US) or coordinates (international), with a visible indicator showing
whether data was served from cache or fetched live.

## Tech Stack


| Layer       | Technology                                              |
| ----------- | ------------------------------------------------------- |
| Framework   | Rails 8.1                                               |
| Ruby        | 3.3.7                                                   |
| Weather API | [WeatherAPI.com](https://www.weatherapi.com/)           |
| Geocoding   | [WeatherAPI.com](https://www.weatherapi.com/) search endpoint |
| HTTP Client | Faraday                                                 |
| Caching     | `Rails.cache` (MemoryStore in dev, Solid Cache in prod) |
| CSS         | Tailwind CSS                                            |
| JS          | Importmaps, Turbo, Stimulus                             |
| Testing     | RSpec, WebMock                                          |
| Deployment  | Kamal, Docker                                           |


## Getting Started

### Prerequisites

- Ruby 3.3.7
- Bundler
- A free API key from [WeatherAPI.com](https://www.weatherapi.com/signup.aspx)

### Setup

```bash
# Clone the repository
git clone <repo-url> && cd weather-forecast-service

# Install dependencies
bundle install

# Set up the database (Solid Cache / Solid Queue schemas)
bin/rails db:prepare

# Configure your weather API key
export WEATHER_API_KEY="your_key_here"

# Start the development server (Rails + Tailwind watcher)
bin/dev
```

The app will be available at `http://localhost:3000`.

### Running Tests

```bash
bundle exec rspec
```

All external HTTP calls are stubbed with WebMock -- no API key is needed to run
the test suite.

## Architecture

### Request Flow

```
User submits address
       |
       v
ForecastsController#index
       |
       v
ForecastLookupService.call(address)
       |
       +---> GeocodingService.call(address)
       |         |
       |         v
       |     WeatherAPI.com search --> GeocodingService::Result
       |         (zip_code from input, city, state, lat, lon)
       |
       +---> Rails.cache.read("forecast:<zip>")
       |         |
       |         +-- HIT  --> mark as cached, return
       |         +-- MISS --> continue
       |
       +---> WeatherService.call(query:, location_data:)
       |         |
       |         v
       |     WeatherAPI.com --> Forecast object
       |
       +---> Rails.cache.write (30-minute TTL)
       |
       v
  Render forecast views
```

### Object Decomposition

The domain model is a **Plain Old Ruby Object** (not backed by ActiveRecord) since
forecast data is transient and sourced from an external API.

```
Forecast
├── location: LocationData
│     ├── city      (String)
│     ├── state     (String)
│     ├── zip_code  (String)
│     └── country   (String)
│
├── current: CurrentWeather
│     ├── temp_f          (Float)
│     ├── temp_c          (Float)
│     ├── condition_text  (String)
│     ├── condition_icon  (String, HTTPS URL)
│     ├── feels_like_f    (Float)
│     ├── humidity        (Integer)
│     └── wind_mph        (Float)
│
├── daily_forecasts: Array<DailyForecast>
│     ├── date            (Date)
│     ├── high_f          (Float)
│     ├── low_f           (Float)
│     ├── condition_text  (String)
│     ├── condition_icon  (String, HTTPS URL)
│     └── chance_of_rain  (Integer)
│
├── cached      (Boolean)  -- was this served from cache?
└── cached_at   (Time)     -- when was the cache entry originally stored?
```

`LocationData`, `CurrentWeather`, and `DailyForecast` are implemented as
`Struct` value objects nested inside the `Forecast` class. This keeps them
co-located, lightweight, and serializable for `Marshal`-based caching.

### Service Layer


| Class                   | Role                                                                                                                                | Pattern            |
| ----------------------- | ----------------------------------------------------------------------------------------------------------------------------------- | ------------------ |
| `ForecastLookupService` | Orchestrates the full geocode-cache-fetch workflow. Single entry point called by the controller.                                    | **Facade**         |
| `GeocodingService`      | Resolves a free-form address to structured location data via WeatherAPI.com search. Extracts zip codes from user input for caching. | **Service Object** |
| `WeatherService`        | Fetches forecast JSON from WeatherAPI.com and maps it to domain objects. Isolates the external API format from the rest of the app. | **Adapter**        |


Each service follows the `ServiceName.call(args)` convention, delegating to
an instance internally. This provides a clean public API while keeping state
contained per invocation.

### Controller

`ForecastsController` has a single `index` action that serves both the empty
search form (GET without params) and the results page (GET with `address` param).
It rescues typed exceptions from the service layer and translates them to
user-friendly flash messages. All business logic lives in the services.

### Views


| Template                    | Purpose                               |
| --------------------------- | ------------------------------------- |
| `index.html.erb`            | Search form + results container       |
| `_cache_indicator.html.erb` | "Cached" / "Live" badge               |
| `_current_weather.html.erb` | Current conditions card               |
| `_daily_forecast.html.erb`  | Single day in the 3-day forecast grid |


## Design Patterns

- **Facade** -- `ForecastLookupService` hides the multi-step workflow
(geocode, cache check, API fetch, cache write) behind a single `.call` method.
- **Adapter** -- `WeatherService` translates the WeatherAPI.com JSON schema
into internal domain objects. Swapping weather providers requires changing
only this class.
- **Value Objects** -- `Struct`-based data carriers (`LocationData`,
`CurrentWeather`, `DailyForecast`) are immutable by convention, cheap to
create, and automatically comparable by value.
- **Service Objects** -- Each service encapsulates one responsibility with a
consistent `.call` interface, keeping controllers thin and logic testable
in isolation.

## Caching Strategy


| Aspect       | Detail                                                                                                     |
| ------------ | ---------------------------------------------------------------------------------------------------------- |
| Key          | `forecast:<zip_code>` (falls back to `forecast:<lat>,<lon>` rounded to 2 decimals when zip is unavailable) |
| TTL          | 30 minutes                                                                                                 |
| Store (dev)  | `ActiveSupport::Cache::MemoryStore`                                                                        |
| Store (prod) | `SolidCache` (SQLite-backed, separate database)                                                            |
| Store (test) | `NullStore` (specs mock cache behavior explicitly)                                                         |
| Indicator    | UI badge shows "Cached" (green) with age, or "Live" (gray)                                                 |


The zip-code key ensures that multiple addresses within the same zip code
share a single cache entry, reducing redundant API calls.

## Scalability Considerations

- **Reduced API load** -- The 30-minute per-zip-code cache means repeated
lookups for the same area hit the cache instead of the external API.
- **Stateless requests** -- No session or database state is required per
request. Horizontal scaling via additional Puma workers or containers is
straightforward.
- **Swappable cache backend** -- `Rails.cache` is backend-agnostic. Moving
from Solid Cache to Redis or Memcached requires only a config change,
enabling shared caching across multiple app servers.
- **Isolated external dependencies** -- Geocoding and weather API calls are
wrapped in service objects with timeouts (5s connect / 5s read on Faraday).
Failures raise typed exceptions that the controller translates to user-facing
messages without crashing the app.
- **Container-ready** -- Dockerfile and Kamal config are included for
single-command production deploys.

## Error Handling


| Error Type                          | User Message                         | Logged As |
| ----------------------------------- | ------------------------------------ | --------- |
| `GeocodingService::ResolutionError` | "We couldn't find that address..."   | `warn`    |
| `WeatherService::ApiError`          | "Unable to retrieve weather data..." | `error`   |
| `StandardError` (unexpected)        | "An unexpected error occurred..."    | `error`   |


## Environment Variables


| Variable           | Required | Description                    |
| ------------------ | -------- | ------------------------------ |
| `WEATHER_API_KEY`  | Yes      | API key from WeatherAPI.com    |
| `RAILS_MASTER_KEY` | Prod     | Decrypts `credentials.yml.enc` |


## Troubleshooting

1. **Valid addresses return "We couldn't find that address"**

   If inputs like `"Newark, CA - 94560"` or `"94560"` produce this error even
   though they are valid, the `WEATHER_API_KEY` environment variable is most
   likely not set.

   - Verify it is available to the Rails process:
     ```bash
     bin/rails console
     > ENV["WEATHER_API_KEY"]
     ```
   - If the value is `nil`, set it before starting the server:
     ```bash
     export WEATHER_API_KEY="your_key_here"
     bin/rails server
     ```
   - Obtain a free API key by signing up at
     [WeatherAPI.com](https://www.weatherapi.com/).

2. **International postal codes are not recognized**

   The WeatherAPI.com free tier search endpoint does not support all international
   postal code formats.

   - US zip codes (e.g. `"94560"`) are resolved correctly.
   - International postal codes (e.g. Indian PIN codes like `"560001"`) may not
     be recognized.
   - **Workaround:** Enter the city and country name instead
     (e.g. `"Mumbai, India"`).
   - Forecasts and caching will work normally using coordinate-based cache keys.


## License

This project is provided as a coding assignment submission.