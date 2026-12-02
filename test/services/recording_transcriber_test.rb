require "test_helper"

class RecordingTranscriberTest < ActiveSupport::TestCase
  setup { @visit = visits(:konbini_ready) }

  test "transcribes the recording as Japanese" do
    @visit.update!(recording: recording_upload)

    stub_transcription(" いらっしゃいませ。\n") do |calls|
      assert_equal "いらっしゃいませ。", RecordingTranscriber.call(@visit)
      assert_equal [{ model: "gpt-transcribe", language: "ja" }], calls.map(&:last)
    end
  end

  test "nothing to transcribe without a recording" do
    stub_transcription(RuntimeError.new("called")) do |calls|
      assert_nil RecordingTranscriber.call(@visit)
      assert_empty calls
    end
  end

  test "nil when the transcription fails" do
    @visit.update!(recording: recording_upload)

    stub_transcription(RubyLLM::ServerError.new("down")) do
      assert_nil RecordingTranscriber.call(@visit)
    end
  end
end
