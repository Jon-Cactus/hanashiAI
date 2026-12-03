class PlacesController < ApplicationController
  def index
    @places = Place.where.not(lat: nil, long: nil)

    if params[:query].present?
      coords = search_coordinates

      if coords
        @center = { lat: coords[0], lng: coords[1] }
        @places = @places.near(coords, 1, units: :km).limit(5)
        flash.now[:notice] = "No places found near #{params[:query]}" if @places.empty?
      else
        flash.now[:alert] = "Couldn't find \"#{params[:query]}\""
        if params[:user_lat].present? && params[:user_lng].present?
          @center = { lat: params[:user_lat].to_f, lng: params[:user_lng].to_f }
        end
        @places = Place.none
      end
    elsif params[:user_lat].present? && params[:user_lng].present?
      user_coords = [params[:user_lat].to_f, params[:user_lng].to_f]
      @center = { lat: user_coords[0], lng: user_coords[1] }
      @places = @places.near(user_coords, 1, units: :km).limit(5)
    else
      @places = @places.limit(5)
      @center = { lat: @places.first.lat, lng: @places.first.long } if @places.any?
    end

    # Each card shows a starter phrase, so load them all at once
    @places = @places.includes(:place_phrases)
    # Numbered markers, in the same order as the cards under the map
    @markers = @places.map { |place| { lat: place.lat, lng: place.long, name: place.name } }
    @user_location = { lat: params[:user_lat].to_f, lng: params[:user_lng].to_f } if user_coordinates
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

  # The phrases the user added on their visits here, one per Japanese text (exact match), like their study cards.
  # Ones that are also starter phrases are listed too, so the list matches "Practice these" (the phrase-picker
  # ticks both copies as one). A mission's kept phrases (prepped copies) aren't the user's own, so they're left out.
  def my_phrases_here
    seen = Set.new
    Phrase.added.for_user_at(current_user, @place).order(:created_at, :id).to_a
          .select { |phrase| phrase.japanese.blank? || seen.add?(phrase.japanese) }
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
