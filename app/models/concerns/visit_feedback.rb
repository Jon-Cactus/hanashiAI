# The listening page's recording and the AI's feedback on the visit, shown on the review page and in the
# visit history. Finishing the visit (with a recording or without) asks for feedback: VisitFeedbackJob
# transcribes the recording (RecordingTranscriber), then VisitFeedbackGenerator looks at everything the
# user did (the phrases they chose, the practice chat and what they typed there, the real conversation)
# and its answer is saved here, with the lines the user said in the recording as the visit's UsedPhrases.
module VisitFeedback
  extend ActiveSupport::Concern

  # OpenAI's limit for one transcription upload
  RECORDING_MAX_SIZE = 25.megabytes
  # Browsers record audio/webm (Chrome, Firefox), audio/mp4 (Safari) or audio/ogg; some label an
  # audio-only recording with its container's video type
  RECORDING_VIDEO_TYPES = %w[video/webm video/mp4].freeze

  included do
    has_one_attached :recording
    # nil for visits finished before feedback existed (the review offers "Get feedback")
    enum :feedback_status, { pending: 0, processing: 1, ready: 2, failed: 3 }, prefix: :feedback
  end

  class_methods do
    # An uploaded recording the transcriber can take: audio, not empty, not too big
    def acceptable_recording?(file)
      return false unless file.respond_to?(:content_type) && file.respond_to?(:size)

      type = file.content_type.to_s.split(";").first.to_s.strip
      (type.start_with?("audio/") || RECORDING_VIDEO_TYPES.include?(type)) &&
        file.size.between?(1, RECORDING_MAX_SIZE)
    end
  end

  # Out of the place: the record button's stop (with the recording) or "Finish without recording".
  # Completes the visit and asks for its feedback. Only from the listening step: returns false otherwise.
  def finish_listening!(audio: nil)
    finished = with_lock do
      next false unless ready?

      self.recording = audio if audio
      update!(status: :completed, feedback_status: :pending)
    end
    VisitFeedbackJob.perform_later(self) if finished
    finished
  end

  # "Try again" after the feedback failed, or "Get feedback" on a visit finished before feedback existed.
  # Returns false while feedback is on its way or once it's there.
  def request_feedback!
    requested = with_lock { completed? && (feedback_status.nil? || feedback_failed?) && feedback_pending! }
    VisitFeedbackJob.perform_later(self) if requested
    requested
  end

  # VisitFeedbackJob's claim on the work, so two jobs never write the same feedback
  def start_feedback!
    with_lock { feedback_pending? && feedback_processing! }
  end

  # Saves VisitFeedbackGenerator's answer. The lines the user said become the visit's UsedPhrases
  # (replacing any from an earlier try); the rest is kept for the review page and the visit history.
  def save_feedback!(result)
    transaction do
      used_phrases.delete_all
      result[:phrases_used].each { |phrase| used_phrases.create!(phrase.merge(speaker: :customer)) }
      update!(feedback: result.except(:phrases_used).deep_stringify_keys, feedback_status: :ready)
    end
  end

  # The feedback's few sentences on how it went
  def feedback_summary
    feedback.to_h["summary"].presence
  end

  # One of the feedback's lists: "went_well" and "to_improve" (strings), "conversation" (the recording's
  # lines: "speaker" traveller/staff, "japanese", "english") and "study_phrases" ("japanese", "romaji",
  # "english")
  def feedback_items(key)
    Array(feedback.to_h[key])
  end

  # The practice chat and what the user typed into "Something else?", in the order they happened
  def practice_log
    messages.where(purpose: %i[prep wish]).order(:id)
  end
end
