# Turns the listening page's recording into text, for VisitFeedbackGenerator. Run by VisitFeedbackJob.
#
#   RecordingTranscriber.call(visit) # => "いらっしゃいませ。ラテをください。…", or nil if it failed
#
# The text has no speaker labels: the feedback's AI works out who said what.
class RecordingTranscriber
  # ruby_llm's default. Not gpt-4o-transcribe-diarize (speaker labels), which OpenAI shuts down in Feb 2027.
  MODEL = "gpt-transcribe"
  ERRORS = [RubyLLM::Error, Faraday::Error, ActiveStorage::FileNotFoundError].freeze

  def self.call(visit)
    new(visit).call
  end

  def initialize(visit)
    @visit = visit
  end

  def call
    return unless @visit.recording.attached?

    # The conversation is in Japanese; the hint keeps short clips from being heard as another language
    RubyLLM.transcribe(@visit.recording, model: MODEL, language: "ja").text.to_s.strip
  rescue *ERRORS => e
    Rails.logger.warn("[RecordingTranscriber] visit #{@visit.id}: #{e.class}: #{e.message}")
    nil
  end
end
