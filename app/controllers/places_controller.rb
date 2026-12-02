class PlacesController < ApplicationController
  def index
    selected = Array(params[:category]).map(&:to_s).reject(&:blank?)

    @selected_categories = if selected.empty? || selected.include?("all")
                             Place::CATEGORIES.keys
                           else
                             selected & Place::CATEGORIES.keys
                           end

    @places = Place.where.not(lat: nil, long: nil)
    @places = @places.where(category: @selected_categories) if selected.any? && !selected.include?("all")

    coords = search_coordinates
    if coords
      @center = { lat: coords[0], lng: coords[1] }
      @places = @places.near(coords, 2, units: :km)
      flash.now[:notice] = "No places found near #{params[:query]}" if @places.empty? && params[:query].present?
    end
    flash.now[:alert] = "Couldn't find \"#{params[:query]}\"" if @query_not_found

    @markers = @places.map do |place|
      {
        lat: place.lat,
        lng: place.long,
        info_window_html: render_to_string(partial: "places/place_box", locals: { place: place })
      }
    end
  end

  def show
    @place = Place.find(params[:id])
    # Fallback: phrases normally start generating when the place is created, but if that
    # failed (or never ran), start again here. Does nothing if the place already has phrases.
    @place.generate_phrases_later
    @generating_phrases = @place.phrases_generating?
    @my_phrases = my_phrases_here
    #Teammates missing below line
    @study_count = current_user.study_phrases_at(@place).count
  end

  def create
  end

  def speak
    text = params[:text].to_s
    @audio_binary = GeminiTtsService.cached_audio(text)
    send_data @audio_binary, type: "audio/wav", disposition: "inline"
  end

  private

  # The user's own phrases from their visits here, minus any already in the key phrases (exact Japanese match)
  def my_phrases_here
    shown = @place.place_phrases.to_set(&:japanese)
    Phrase.for_user_at(current_user, @place).order(:created_at).to_a
          .select { |phrase| phrase.japanese.blank? || shown.add?(phrase.japanese) }
  end

  # A place query that geocodes wins. A query that doesn't geocode is reported and ignored, so the map stays
  # on the user's location (user_lat/user_lng, set by the Stimulus controller and kept by the search form).
  def search_coordinates
    if params[:query].present?
      query_coords = Geocoder.search(params[:query]).first&.coordinates
      return query_coords if query_coords

      @query_not_found = true
    end
    user_coordinates
  end

  def user_coordinates
    return unless params[:user_lat].present? && params[:user_lng].present?

    [params[:user_lat].to_f, params[:user_lng].to_f]
  end
end
