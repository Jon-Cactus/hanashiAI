class PhrasesController < ApplicationController
  before_action :set_phrase, except: :create

  # The study button (phrases/_study_button), wherever a phrase shows: puts it on the user's study list
  # (User#add_to_study_list; one already there is left as it is), from the visit it was seen on (visit_id) or
  # just its place (place_id: a starter phrase on the place page). Turbo flips every button for that phrase
  # on the page to "on your study list".
  def create
    visit = current_user.visits.find(params[:visit_id]) if params[:visit_id].present? # others' visits: a 404
    place = visit&.place || Place.find(params[:place_id])
    @phrase = current_user.add_to_study_list(**study_params, place: place, visit: visit)
    flash.now[:alert] = @phrase.errors.full_messages.to_sentence unless @phrase.persisted?

    respond_to do |format|
      format.turbo_stream { render :create, status: @phrase.persisted? ? :ok : :unprocessable_entity }
      format.html { redirect_back_or_to back_path, allow_other_host: false, alert: flash.now[:alert] }
    end
  end

  # Fixing a phrase the AI (or the user) got wrong
  def edit
  end

  def update
    if @phrase.update(edit_params)
      redirect_to back_path, notice: "Phrase updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # Removing a phrase from the study list deletes it (it also leaves the visit's added phrases).
  # The × on the mission page removes one of the mission's phrases the same way.
  def destroy
    @phrase.destroy!
    redirect_to back_path, notice: "Phrase removed.", status: :see_other
  end

  private

  # Scoped to the signed-in user, so other people's phrases are a 404
  def set_phrase
    @phrase = current_user.phrases.find(params[:id])
  end

  # Back to the flashcards when the edit started there, otherwise to the visit details (or the place page, for
  # a phrase added there). Only these fixed places: never a URL from params.
  def back_path
    visit = @phrase.visit
    if params[:from] == "study"
      study_path
    elsif params[:from] == "mission" && visit
      mission_visit_path(visit)
    elsif params[:from] == "place" || visit.nil?
      place_path(@phrase.place)
    else
      visit_path(visit)
    end
  end
  helper_method :back_path

  # The phrase as the button showed it. A speaker that isn't one of Phrase's is a staff line, as the
  # feedback's suggestions are.
  def study_params
    text = params.expect(phrase: %i[japanese romaji english speaker])
    speaker = text[:speaker].presence_in(Phrase.speakers.keys) || "staff"
    { japanese: text[:japanese], romaji: text[:romaji], english: text[:english], speaker: speaker }
  end

  def edit_params
    params.expect(phrase: %i[japanese romaji english]).to_h.transform_values { |value| value.to_s.strip }
  end
end
