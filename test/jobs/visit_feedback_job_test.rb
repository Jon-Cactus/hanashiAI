require "test_helper"

class VisitFeedbackJobTest < ActiveJob::TestCase
  include RubyLLM::TestHelper

  FEEDBACK = {
    summary: "You ordered your latte smoothly.",
    went_well: ["You greeted the staff first"],
    to_improve: ["Say 袋は大丈夫です (Fukuro wa daijoubu desu) to turn down a bag"],
    conversation: [{ speaker: "staff", japanese: "いらっしゃいませ", english: "Welcome" },
                   { speaker: "traveller", japanese: "ラテをください", english: "A latte, please" }],
    phrases_used: [{ japanese: "ラテをください", romaji: "Rate o kudasai", english: "A latte, please" }],
    study_phrases: [{ japanese: "店内でお召し上がりですか？", romaji: "Tennai de omeshiagari desu ka?",
                      english: "Is that for here?" }]
  }.freeze

  setup do
    @visit = users(:newcomer).start_mission!(places(:cafe))
    @visit.ready!
  end

  def finish(audio: recording_upload)
    @visit.finish_listening!(audio: audio)
  end

  def perform_with(transcript:, reply:)
    stub_transcription(transcript) do |calls|
      stub_replies(*Array(reply))
      @streams = capture_turbo_stream_broadcasts([@visit, :feedback]) { VisitFeedbackJob.perform_now(@visit) }
      @transcribe_calls = calls
    end
    @visit.reload
  end

  test "with a recording: transcribes it, writes the feedback and the phrases used, and shows them on open pages" do
    finish
    perform_with(transcript: "いらっしゃいませ。ラテをください。", reply: FEEDBACK.to_json)

    assert @visit.feedback_ready?
    assert_equal "いらっしゃいませ。ラテをください。", @visit.transcript
    assert_equal "You ordered your latte smoothly.", @visit.feedback_summary
    assert_equal ["You greeted the staff first"], @visit.feedback_items("went_well")
    assert_equal %w[staff traveller], @visit.feedback_items("conversation").pluck("speaker")
    assert_equal ["店内でお召し上がりですか？"], @visit.feedback_items("study_phrases").pluck("japanese")
    assert_nil @visit.feedback["phrases_used"] # kept as UsedPhrases instead
    assert_equal ["ラテをください"], @visit.used_phrases.pluck(:japanese)
    assert @visit.used_phrases.all?(&:customer?)

    audio, options = @transcribe_calls.sole
    assert_equal @visit.recording.blob, audio.blob
    assert_equal({ model: "gpt-transcribe", language: "ja" }, options)

    assert_equal VisitFeedbackJob::PARTS.values.sort, @streams.pluck("target").sort
    assert @streams.all? { |stream| stream["action"] == "replace" }
    assert_includes @streams.find { |s| s["target"] == "visit-feedback" }.to_html, "You ordered your latte smoothly."
    assert_includes @streams.find { |s| s["target"] == "visit-conversation" }.to_html, "いらっしゃいませ"
  end

  test "without a recording: feedback on the practice only, with no conversation or phrases used" do
    finish(audio: nil)
    perform_with(transcript: RuntimeError.new("nothing to transcribe"), reply: FEEDBACK.to_json)

    assert_empty @transcribe_calls
    assert @visit.feedback_ready?
    assert_nil @visit.transcript
    assert_empty @visit.feedback_items("conversation") # the AI's conversation is ignored without a recording
    assert_empty @visit.used_phrases
    assert_equal 1, @visit.feedback_items("study_phrases").size
  end

  test "transcription failing: the feedback is marked failed and the page offers Try again" do
    finish
    perform_with(transcript: RubyLLM::ServerError.new("down"), reply: FEEDBACK.to_json)

    assert @visit.feedback_failed?
    assert_nil @visit.transcript
    assert_nil @visit.feedback
    assert_includes @streams.find { |s| s["target"] == "visit-feedback" }.to_html, "Try again"
  end

  test "the AI failing keeps the transcript, so the retry doesn't transcribe again" do
    finish
    perform_with(transcript: "ラテをください。", reply: RubyLLM::ServerError.new("down"))
    assert @visit.feedback_failed?
    assert_equal "ラテをください。", @visit.transcript

    assert @visit.request_feedback!
    perform_with(transcript: RuntimeError.new("transcribed twice"), reply: FEEDBACK.to_json)

    assert_empty @transcribe_calls
    assert @visit.feedback_ready?
  end

  test "an answer without a summary isn't feedback" do
    finish
    perform_with(transcript: "ラテをください。", reply: FEEDBACK.merge(summary: " ").to_json)

    assert @visit.feedback_failed?
    assert_empty @visit.used_phrases
  end

  test "a job that finds the feedback taken by another does nothing" do
    finish
    @visit.feedback_processing!
    perform_with(transcript: RuntimeError.new("transcribed"), reply: FEEDBACK.to_json)

    assert @visit.feedback_processing?
    assert_empty @transcribe_calls
    assert_empty @streams
  end

  test "the AI's text is escaped on its way to the page" do
    finish
    perform_with(transcript: "ラテ", reply: FEEDBACK.merge(summary: "<b>Great</b> job").to_json)

    html = @streams.find { |s| s["target"] == "visit-feedback" }.to_html
    assert_includes html, "&lt;b&gt;Great&lt;/b&gt; job"
  end

  test "the visit was deleted before the job ran" do
    finish
    @visit.destroy!
    assert_nothing_raised { perform_enqueued_jobs(only: VisitFeedbackJob) }
  end
end
