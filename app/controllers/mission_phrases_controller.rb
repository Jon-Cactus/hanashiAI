# "Update my phrases" on the mission's own place page, while getting ready: the phrases ticked there
# replace the mission's kept ones (Visit#mission_phrases, which the mission page shows).
class MissionPhrasesController < ApplicationController
  include PlacePhraseChoice

  def update
    visit = current_user.visits.find(params[:visit_id]) # other people's visits are a 404
    ids = chosen_place_phrase_ids
    return too_few_phrases(visit.place) if too_few_place_phrases?(ids)

    if visit.change_mission_phrases!(ids)
      MissionTitleJob.perform_later(visit) # the new phrases may make a different mission
      flash[:notice] = "Your phrases are saved to your mission"
    end
    redirect_to place_path(visit.place), status: :see_other
  end
end
