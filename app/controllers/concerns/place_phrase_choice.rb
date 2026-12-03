# The phrases ticked on a place page (the phrase-picker lists: the starter phrases and "Your added phrases"):
# "Choose this place" / "Swap to this place" (VisitsController#create) and each tap once chosen
# (MissionPhrasesController).
module PlacePhraseChoice
  extend ActiveSupport::Concern

  private

  # The ticked PlacePhrase ids
  def chosen_place_phrase_ids
    Array(params[:place_phrase_ids]).compact_blank.map(&:to_i)
  end

  # The ticked ids of the user's own phrases there ("Your added phrases")
  def chosen_own_phrase_ids
    Array(params[:phrase_ids]).compact_blank.map(&:to_i)
  end

  # Some, but fewer than Visit::MISSION_PHRASE_COUNT, from both lists (none is fine: the default picks)
  def too_few_place_phrases?(ids)
    ids.size.between?(1, Visit::MISSION_PHRASE_COUNT - 1)
  end

  # The phrase-picker controller stops this on the page; this is for anything that gets past it
  def too_few_phrases(place)
    redirect_to place_path(place), status: :see_other,
                                   alert: "Choose at least #{Visit::MISSION_PHRASE_COUNT} phrases, " \
                                          "or none and we'll choose for you."
  end
end
