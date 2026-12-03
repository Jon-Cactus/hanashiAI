class PhrasesController < ApplicationController
  before_action :set_visit, only: :create
  before_action :set_phrase, except: :create

  # "Add" on a phrase the visit's feedback suggests studying: saves it as a private "heard" phrase on
  # the visit, which puts it on the user's study list.
  def create
    @phrase = build_phrase
    saved = @phrase.save
    @suggestion_index = Integer(params[:suggestion], exception: false)

    respond_to do |format|
      format.turbo_stream { render :create, status: saved ? :ok : :unprocessable_entity }
      format.html do
        redirect_to review_visit_path(@visit), alert: (@phrase.errors.full_messages.to_sentence unless saved)
      end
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

  # Removing a phrase from the study list deletes it (it also leaves the visit's added phrases)
  def destroy
    @phrase.destroy!
    redirect_to back_path, notice: "Phrase removed.", status: :see_other
  end

  private

  def set_visit
    @visit = current_user.visits.find(params[:visit_id])
  end

  # Scoped to the signed-in user's visits, so other people's phrases are a 404
  def set_phrase
    @phrase = Phrase.joins(:visit).where(visits: { user_id: current_user.id }).find(params[:id])
  end

  # Back to the flashcards when the edit started there, otherwise to the visit details.
  # Only these two fixed places: never a URL from params.
  def back_path
    if params[:from] == "study"
      study_path
    elsif params[:from] == "mission"
      mission_visit_path(@phrase.visit)
    elsif params[:from] == "place"
      place_path(@phrase.visit.place)
    else
      visit_path(@phrase.visit)
    end
  end
  helper_method :back_path

  # Adding a phrase already on this visit's study list is a no-op (exact Japanese match). One of the
  # visit's chosen phrases can still be added: the feedback suggests it when the user struggled with it.
  def build_phrase
    phrase = @visit.phrases.heard.find_or_initialize_by(japanese: phrase_params[:japanese].to_s.strip)
    return phrase if phrase.persisted?

    phrase.assign_attributes(source: :heard, speaker: :staff,
                             romaji: phrase_params[:romaji], english: phrase_params[:english])
    phrase
  end

  def phrase_params
    params.expect(phrase: %i[japanese romaji english])
  end

  def edit_params
    phrase_params.to_h.transform_values { |value| value.to_s.strip }
  end
end
