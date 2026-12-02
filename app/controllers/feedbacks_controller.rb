# "Try again" when the AI's feedback failed, or "Get feedback" on a visit finished before feedback
# existed (review page and visit details): asks VisitFeedbackJob for it again, and shows it's on its way.
class FeedbacksController < ApplicationController
  before_action :set_visit

  def create
    @visit.request_feedback!

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to(@visit.reviewed? ? visit_path(@visit) : review_visit_path(@visit), status: :see_other) }
    end
  end

  private

  # Scoped to the signed-in user, so other people's visits are a 404
  def set_visit
    @visit = current_user.visits.find(params[:visit_id])
  end
end
