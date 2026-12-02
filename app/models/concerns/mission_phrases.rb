# A mission's phrases: the starter phrases (PlacePhrase) chosen on the place page, copied onto the
# visit as its prepped phrases. Chosen with "Choose this place" (User#start_mission! → keep_place_phrases),
# then changed with each tap on the place page while getting ready (change_mission_phrases!).
module MissionPhrases
  extend ActiveSupport::Concern

  # On the mission's own place page, its phrases can still be changed while getting ready
  def phrases_changeable_at?(other_place)
    mission? && active? && place_id == other_place.id
  end

  # The phrases chosen on the place page for this mission, in the place's conversation order
  def mission_phrases
    phrases.prepped.order(:created_at, :id)
  end

  # The place's starter phrases this mission kept, ticked when the place page is shown again.
  # Kept phrases are copies, so they're matched on their Japanese text (exactly).
  def kept_place_phrase_ids
    place.place_phrases.where(japanese: phrases.prepped.select(:japanese)).pluck(:id)
  end

  # A tap on the place page: exactly the phrases ticked there (PlacePhrase ids; any number, even none)
  # replace the kept ones, and the mission's line is cleared so MissionTitleJob writes it again.
  # Only while getting ready; returns false otherwise. The lock stops a double tap keeping both sets.
  def change_mission_phrases!(place_phrase_ids)
    with_lock do
      return false unless mission? && active?

      phrases.prepped.delete_all
      copy_place_phrases(place.place_phrases.where(id: place_phrase_ids))
      update!(mission_title: nil)
    end
  end

  # Phrases can be taken off freely while getting ready, but a mission needs Visit::MISSION_PHRASE_COUNT of
  # them to go out and listen ("I'm here: start listening"): how many more it needs (0 when enough,
  # and for visits from before the mission bar, which have no chosen phrases)
  def phrases_still_needed
    return 0 unless mission?

    [Visit::MISSION_PHRASE_COUNT - mission_phrases.count, 0].max
  end

  # Copies the chosen starter phrases (PlacePhrase ids; others are ignored) onto the visit as its
  # prepped phrases, which the review's "Which phrases did you use?" list offers first. None chosen:
  # the default picks.
  def keep_place_phrases(place_phrase_ids)
    chosen = place_phrase_ids.present? ? place.place_phrases.where(id: place_phrase_ids) : default_place_phrases
    copy_place_phrases(chosen)
  end

  private

  # Starter phrases (PlacePhrase) copied onto the visit as its prepped phrases
  def copy_place_phrases(place_phrases)
    place_phrases.each do |place_phrase|
      phrases.create!(place_phrase.slice(:japanese, :romaji, :english, :speaker).merge(source: :prepped))
    end
  end

  # For a user who chose no phrases: the place's ordering and choosing-options lines (the heart of
  # the conversation), topped up with its first lines if there aren't enough
  def default_place_phrases
    starters = place.place_phrases.to_a
    heart = starters.select { |phrase| phrase.ordering? || phrase.details? }
    (heart + starters).uniq.first(Visit::MISSION_PHRASE_COUNT)
  end
end
