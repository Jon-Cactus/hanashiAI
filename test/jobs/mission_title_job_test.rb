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

  test "after a change of phrases, the job for the latest phrases writes the line" do
    stub_replies({ mission: "Order a latte to go" }.to_json)

    MissionTitleJob.perform_now(@visit, @visit.mission_phrases.ids)

    assert_equal "Order a latte to go", @visit.reload.mission_title
  end

  test "phrases changed again before the job runs: it leaves the line to the later job, without asking the AI" do
    old_ids = @visit.mission_phrases.ids
    @visit.change_mission_phrases!(places(:cafe).place_phrases.ids)

    with_generator(->(_visit) { flunk "asked the AI for the old phrases" }) do
      MissionTitleJob.perform_now(@visit, old_ids)
    end
    assert_nil @visit.reload.mission_title
  end

  test "phrases changed again while the AI writes: the line isn't saved for the old phrases" do
    old_ids = @visit.mission_phrases.ids
    new_ids = places(:cafe).place_phrases.ids
    generator = lambda do |visit|
      visit.change_mission_phrases!(new_ids) # a tap while the AI is writing
      "Order a latte to go"
    end

    streams = capture_turbo_stream_broadcasts([@visit, :mission]) do
      with_generator(generator) { MissionTitleJob.perform_now(@visit, old_ids) }
    end

    assert_nil @visit.reload.mission_title
    assert_empty streams
  end

  test "a mission swapped before the job runs is skipped" do
    MissionTitleJob.perform_later(@visit)
    @visit.destroy

    assert_nothing_raised { perform_enqueued_jobs(only: MissionTitleJob) }
  end

  private

  # MissionTitleGenerator.call replaced for the block (Minitest 6 has no #stub without minitest-mock)
  def with_generator(fake)
    original = MissionTitleGenerator.method(:call)
    MissionTitleGenerator.define_singleton_method(:call, &fake)
    yield
  ensure
    MissionTitleGenerator.define_singleton_method(:call, original)
  end
end
