require "test_helper"

class MissionTitleJobTest < ActiveJob::TestCase
  include RubyLLM::TestHelper

  setup do
    @visit = users(:newcomer).start_mission!(places(:cafe))
  end

  test "saves the AI's mission line and pushes it into the open mission bar" do
    stub_replies({ mission: "Order a latte to go" }.to_json)

    streams = capture_turbo_stream_broadcasts([@visit, :mission]) { MissionTitleJob.perform_now(@visit) }

    assert_equal "Order a latte to go", @visit.reload.mission_title
    assert_equal "update", streams.first["action"]
    assert_equal ".mission-title", streams.first["targets"]
    assert_includes streams.first.to_html, "Order a latte to go"
  end

  test "the AI's line is escaped on its way to the page" do
    stub_replies({ mission: "Order <b>tea</b>" }.to_json)

    streams = capture_turbo_stream_broadcasts([@visit, :mission]) { MissionTitleJob.perform_now(@visit) }

    assert_includes streams.first.to_html, "Order &lt;b&gt;tea&lt;/b&gt;"
  end

  test "with the AI unavailable, the mission keeps the default line" do
    stub_replies RubyLLM::ServerError.new("down")

    streams = capture_turbo_stream_broadcasts([@visit, :mission]) { MissionTitleJob.perform_now(@visit) }

    assert_nil @visit.reload.mission_title
    assert_equal Visit::DEFAULT_MISSION_TITLE, @visit.display_mission_title
    assert_empty streams
  end

  test "a mission swapped before the job runs is skipped" do
    MissionTitleJob.perform_later(@visit)
    @visit.destroy

    assert_nothing_raised { perform_enqueued_jobs(only: MissionTitleJob) }
  end
end
