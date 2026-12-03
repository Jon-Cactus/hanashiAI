class VisitsController < ApplicationController
  include PlacePhraseChoice

  before_action :set_visit, except: %i[index create]

  # "Choose this place" on the place page: starts the mission with the phrases chosen there, starter
  # phrases and the user's own (at least Visit::MISSION_PHRASE_COUNT, or none for the default picks),
  # and stays on the place page, with the mission now in the mission bar. One mission at a time: "Swap
  # to this place" (swap=1) replaces a mission that's still getting ready somewhere else.
  def create
    place = Place.find(params[:place_id])
    ids = chosen_place_phrase_ids
    own_ids = chosen_own_phrase_ids
    return too_few_phrases(place) if too_few_place_phrases?(ids + own_ids)

    visit = current_user.start_mission!(place, ids, own_phrase_ids: own_ids, swap: params[:swap] == "1")
    if visit
      MissionTitleJob.perform_later(visit)
      visit.start_practice_later # so "Practice with AI" opens on the staff's first line
    end
    redirect_to place_path(place), status: :see_other
  end

  # The mission bar opened up while getting ready: practice, the chosen phrases, then off to listen.
  # Later steps have their own pages.
  def mission
    return redirect_to(helpers.mission_page_path(@visit)) unless @visit.active?

    @phrases = @visit.mission_phrases
  end

  # "Swap place" on the mission page: clears the mission (only while getting ready) and back to the map
  def destroy
    @visit.destroy if @visit.active?
    redirect_to places_path, status: :see_other
  end

  # The visit history: reviewed visits grouped by place, most recent place first
  def index
    @history = current_user.visit_history
    visit_ids = @history.values.flatten.map(&:id)
    # Counted per visit in two queries, for the "2 used · 1 added" line on each card
    @used_counts = UsedPhrase.where(visit_id: visit_ids).group(:visit_id).count
    @added_counts = Phrase.heard.where(visit_id: visit_ids).group(:visit_id).count
  end

  # Before the visit: the practice chat. Out at the place: the listening page.
  # After: the visit's details (rating, phrases used and added).
  def show
    # Out at the place: show the listening page instead of the practice chat
    return render :listening if @visit.ready?

    # Never an empty chat: one whose first line failed or got lost asks again (it shows the typing bubble)
    @visit.start_practice_later if @visit.active?
    @messages = @visit.messages.prep.order(:id)
    @choices = @visit.prep["choices"] || []
  end

  # "I'm here: start listening" on the mission page (and "I'm ready!" on the practice page): off to the
  # place, show page becomes the listening page. A mission with too few phrases stays getting ready.
  def ready
    if @visit.active? && @visit.phrases_still_needed.positive?
      return redirect_to(mission_visit_path(@visit), alert: "Choose at least #{Visit::MISSION_PHRASE_COUNT} " \
                                                            "phrases before you go.")
    end

    @visit.ready! if @visit.active?
    redirect_to visit_path(@visit)
  end

  # "Finish without recording" on the listening page (the record button's stop goes through
  # RecordingsController): on to the review, where the AI's feedback on the practice arrives
  def complete
    @visit.finish_listening!
    redirect_to review_visit_path(@visit)
  end

  # The post-visit page, feedback and review in one: rating form (or the saved rating once submitted),
  # the AI's feedback, the real conversation, the preparation, phrases to add to the study list, and
  # the "what did you hear?" chat.
  def review
    @messages = @visit.messages.review.order(:id)
  end

  # The input on the practice page: the user typed what they want (in English),
  # so the AI rewrites the 3 choices in Japanese. Stays on the same page (Turbo Stream).
  # What they typed is kept for the visit's feedback.
  def wish
    text = params[:wish].to_s.strip.first(100)
    @visit.messages.wish.create(role: "user", content: text) if text.present?
    PracticeMessageJob.perform_later(@visit, text)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to visit_path(@visit) }
    end
  end

  def update
    @visit.complete_review!(rating: review_params[:rating])
    review_saved
  rescue ActiveRecord::RecordInvalid
    review_invalid
  end

  private

  # Saved ("Finish" in the mission bar, or "Done"): on to the map of nearby places
  def review_saved
    redirect_to places_path, notice: "Visit saved", status: :see_other
  end

  def review_invalid
    respond_to do |format|
      format.turbo_stream { render :update, status: :unprocessable_entity }
      format.html do
        @messages = @visit.messages.review.order(:id)
        render :review, status: :unprocessable_entity
      end
    end
  end

  # Scoped to the signed-in user, so other people's visits are a 404.
  def set_visit
    @visit = current_user.visits.find(params[:id])
  end

  # fetch, not require: an empty submission should re-show the form, not 400
  def review_params
    params.fetch(:visit, {}).permit(:rating)
  end
end
