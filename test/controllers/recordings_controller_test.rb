require "test_helper"

# The listening page's record button: stopping uploads the recording, which finishes the visit
class RecordingsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveJob::TestHelper

  setup do
    @visit = visits(:konbini_ready)
    sign_in users(:traveller)
  end

  def upload(visit = @visit, recording: recording_upload)
    post visit_recording_path(visit), params: { recording: recording }, headers: { "Accept" => "application/json" }
  end

  test "saves the recording, finishes the visit, asks for feedback and says to go to the review" do
    assert_enqueued_with(job: VisitFeedbackJob, args: [@visit]) { upload }

    assert_response :created
    assert_equal review_visit_path(@visit), response.parsed_body["location"]
    @visit.reload
    assert @visit.completed?
    assert @visit.feedback_pending?
    assert @visit.recording.attached?
    assert_equal "conversation.webm", @visit.recording.filename.to_s
  end

  test "Safari's mp4 recordings are taken too" do
    upload(recording: recording_upload(content_type: "audio/mp4"))
    assert_response :created
  end

  test "anything but audio is turned away, and the visit stays at Listen" do
    upload(recording: recording_upload(content_type: "text/plain"))

    assert_response :unprocessable_entity
    assert response.parsed_body["error"].present?
    assert @visit.reload.ready?
    assert_not @visit.recording.attached?
  end

  test "no file is turned away" do
    post visit_recording_path(@visit), params: { recording: "not a file" }
    assert_response :unprocessable_entity
    assert @visit.reload.ready?
  end

  test "a retry after a lost answer finds the recording saved, without asking for feedback twice" do
    upload
    assert_no_enqueued_jobs(only: VisitFeedbackJob) { upload }

    assert_response :created
    assert_equal review_visit_path(@visit), response.parsed_body["location"]
  end

  test "a visit finished without recording takes no recording" do
    @visit.finish_listening!
    upload

    assert_response :conflict
    assert_not @visit.reload.recording.attached?
  end

  test "another user's visit is a 404" do
    other = visits(:other_users_visit)
    upload(other)

    assert_response :not_found
    assert other.reload.ready?
  end
end
