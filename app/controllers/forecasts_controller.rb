# frozen_string_literal: true

# ForecastsController handles the forecast search page.
# It accepts a GET request to /forecasts with an address parameter, delegates to 
# ForecastLookupService, and renders the results inline. If the address is not present,
# it renders the empty search form.
class ForecastsController < ApplicationController
  
  # GET /forecasts (also the root path)
  # When the +address+ param is present, performs a lookup and renders results inline. 
  # Otherwise, renders the empty search form.
  def index
    return unless params[:address].present?

    @address = params[:address]
    @forecast = ForecastLookupService.call(@address)
  rescue GeocodingService::ResolutionError => e
    flash.now[:alert] = "We couldn't find that address. Please try a more specific address or zip code."
    Rails.logger.warn("[ForecastsController] Geocoding failed: #{e.message}")
  rescue WeatherService::ApiError => e
    flash.now[:alert] = "Unable to retrieve weather data at this time. Please try again later."
    Rails.logger.error("[ForecastsController] Weather API error: #{e.message}")
  rescue StandardError => e
    flash.now[:alert] = "An unexpected error occurred. Please try again."
    Rails.logger.error("[ForecastsController] Unexpected error: #{e.class} - #{e.message}")
  end
end
