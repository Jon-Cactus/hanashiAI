# A mission's phrases: the starter phrases (PlacePhrase) and the user's own added phrases (Phrase, "Your added
# phrases") chosen on the place page, copied onto the visit as its prepped phrases. Chosen with "Choose this
# place" (User#start_mission! → keep_place_phrases), then changed with each tap on the place page while
# getting ready (change_mission_phrases!).
module MissionPhrases
  extend ActiveSupport::Concern

  # On the mission's own place page, its phrases can still be changed while getting ready
  def phrases_changeable_at?(other_place)
    mission? && active? && place_id == other_place.id
  end

  # The phrases chosen on the place page for this mission: starter phrases in the place's conversation
  # order, then the user's own
  def mission_phrases
    phrases.prepped.order(:created_at, :id)
  end

  # The place's starter phrases this mission kept, ticked when the place page is shown again.
  # Kept phrases are copies, so they're matched on their Japanese text (exactly).
  def kept_place_phrase_ids
    place.place_phrases.where(japanese: phrases.prepped.select(:japanese)).pluck(:id)
  end

  # Which of the user's own phrases (those listed under "Your added phrases") this mission kept. Matched on
  # all their text (exactly), as an added phrase may have no Japanese.
  def kept_own_phrase_ids(own_phrases)
    kept = phrases.prepped.pluck(:japanese, :romaji, :english).to_set
    own_phrases.select { |phrase| kept.include?([phrase.japanese, phrase.romaji, phrase.english]) }.map(&:id)
  end

  # A tap on the place page: exactly the phrases ticked there (PlacePhrase ids and the user's own Phrase ids;
  # any number, even none) replace the kept ones, and the mission's line is cleared so MissionTitleJob writes
  # it again. Only while getting ready; returns false otherwise. The lock stops a double tap keeping both sets.
  def change_mission_phrases!(place_phrase_ids, own_phrase_ids = [])
    with_lock do
      return false unless mission? && active?

      phrases.prepped.delete_all
      copy_phrases(place.place_phrases.where(id: place_phrase_ids))
      copy_phrases(own_phrases_here.where(id: own_phrase_ids))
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

  # Copies the chosen starter phrases (PlacePhrase ids) and the user's own added phrases here (Phrase ids)
  # onto the visit as its prepped phrases, which the review lists, marked used or not from the recording.
  # Ids of other places' or other users' phrases are ignored. None chosen: the default picks.
  def keep_place_phrases(place_phrase_ids, own_phrase_ids = [])
    return copy_phrases(default_place_phrases) if place_phrase_ids.blank? && own_phrase_ids.blank?

    copy_phrases(place.place_phrases.where(id: place_phrase_ids))
    copy_phrases(own_phrases_here.where(id: own_phrase_ids))
  end

  private

  # Starter phrases (PlacePhrase) or the user's own phrases (Phrase) copied onto the visit as its prepped phrases.
  # A phrase the user added can also be a starter phrase, ticked in both lists: it's kept once (the starter's
  # copy, as those are copied first).
  def copy_phrases(chosen)
    kept = phrases.prepped.pluck(:japanese).compact_blank.to_set
    chosen.each do |phrase|
      next if phrase.japanese.present? && !kept.add?(phrase.japanese)

      phrases.create!(phrase.slice(:japanese, :romaji, :english, :speaker).merge(source: :prepped))
    end
  end

  # The phrases the user added on their visits here: the ones they can take on a mission
  def own_phrases_here
    Phrase.added.for_user_at(user, place).order(:created_at, :id)
  end

  # For a user who chose no phrases: the place's ordering and choosing-options lines (the heart of
  # the conversation), topped up with its first lines if there aren't enough
  def default_place_phrases
    starters = place.place_phrases.to_a
    heart = starters.select { |phrase| phrase.ordering? || phrase.details? }
    (heart + starters).uniq.first(Visit::MISSION_PHRASE_COUNT)
  end
end
