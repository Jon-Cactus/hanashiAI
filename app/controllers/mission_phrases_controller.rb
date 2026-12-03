# Tapping a phrase on the mission's own place page, while getting ready: the phrase-picker controller
# sends every ticked phrase each time (any number, even none: the mission needs
# Visit::MISSION_PHRASE_COUNT only to start listening), and they replace the mission's kept ones
# (Visit#mission_phrases, which the mission page shows). It answers with the mission bar, its line back
# to the default until MissionTitleJob has written one for the new phrases.
class MissionPhrasesController < ApplicationController
  include PlacePhraseChoice

  # Taps in quick succession: only the last one's phrases get a new mission line (MissionTitleJob)
  TITLE_DELAY = 2.seconds

  def update
    @visit = current_user.visits.find(params[:visit_id]) # other people's visits are a 404
    changed = @visit.change_mission_phrases!(chosen_place_phrase_ids, chosen_own_phrase_ids)
    MissionTitleJob.set(wait: TITLE_DELAY).perform_later(@visit, @visit.mission_phrases.ids) if changed
    respond_to do |format|
      # Out listening already (from another tab): the page reloads to show the phrases locked
      format.turbo_stream { changed ? render_mission_bar : head(:conflict) }
      format.html { redirect_to place_path(@visit.place), status: :see_other }
    end
  end

  private

  def render_mission_bar
    render turbo_stream: turbo_stream.replace("mission-bar", partial: "shared/mission_bar",
                                                             locals: { visit: @visit })
  end
end
