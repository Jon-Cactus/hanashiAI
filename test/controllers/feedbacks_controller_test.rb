require "test_helper"

# "Try again" / "Get feedback" on the AI's feedback
class FeedbacksControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveJob::TestHelper

  setup do
    @visit = visits(:konbini_ready)
    @visit.update!(status: :completed, feedback_status: :failed)
    sign_in users(:traveller)
  end

  test "Try again asks for the feedback again and shows it's on its way" do
    assert_enqueued_with(job: VisitFeedbackJob, args: [@visit]) do
      post visit_feedback_path(@visit), as: :turbo_stream
    end

    assert @visit.reload.feedback_pending?
    assert_select "turbo-stream[action=replace][target='visit-feedback']", text: /Looking over your practice/
    assert_select "turbo-stream[target='study-picks']"
  end

  test "Get feedback on a visit from before feedback existed" do
    @visit.update!(feedback_status: nil)
    assert_enqueued_jobs(1, only: VisitFeedbackJob) { post visit_feedback_path(@visit) }

    assert_redirected_to review_visit_path(@visit)
    assert @visit.reload.feedback_pending?
  end

  test "feedback that's there or on its way isn't asked for again" do
    %i[ready processing].each do |status|
      @visit.update!(feedback_status: status)
      assert_no_enqueued_jobs { post visit_feedback_path(@visit) }
      assert_equal status.to_s, @visit.reload.feedback_status
    end
  end

  test "from the visit details, back to them" do
    @visit.complete_review!(rating: "okay")
    post visit_feedback_path(@visit)
    assert_redirected_to visit_path(@visit)
  end

  test "another user's visit is a 404" do
    other = visits(:other_users_visit)
    other.update!(status: :completed, feedback_status: :failed)
    post visit_feedback_path(other)

    assert_response :not_found
    assert other.reload.feedback_failed?
  end
end
