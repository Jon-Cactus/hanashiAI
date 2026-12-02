# The listening page's record button: when it stops, the recorder Stimulus controller uploads the
# recording here, which finishes the visit and asks for its feedback (Visit#finish_listening!).
# Answers in JSON with where to go next (the review), or why the recording couldn't be saved.
class RecordingsController < ApplicationController
  before_action :set_visit

  def create
    audio = params[:recording]
    return render_error("That recording couldn't be used.", :unprocessable_entity) unless
      Visit.acceptable_recording?(audio)

    # Already attached: the answer to an earlier upload got lost and this is the retry
    if @visit.finish_listening!(audio: audio) || @visit.recording.attached?
      render json: { location: review_visit_path(@visit) }, status: :created
    else
      render_error("This visit is already finished.", :conflict)
    end
  end

  private

  # Scoped to the signed-in user, so other people's visits are a 404
  def set_visit
    @visit = current_user.visits.find(params[:visit_id])
  end

  def render_error(message, status)
    render json: { error: message }, status: status
  end
end
