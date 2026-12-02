# Writes a finished visit's feedback in the background (enqueued by Visit#finish_listening! and
# Visit#request_feedback!): transcribes the recording, if there is one (RecordingTranscriber), then asks
# VisitFeedbackGenerator for the feedback, and swaps it into the review page or the visit details if one
# is open (turbo_stream_from visit, :feedback). If an AI step fails, the feedback is marked failed and
# the page offers "Try again".
class VisitFeedbackJob < ApplicationJob
  queue_as :default
  # The visit was deleted before the job ran
  discard_on ActiveJob::DeserializationError

  # The parts of the pages that show the feedback (partial => element id); a page without one skips it
  PARTS = {
    "visits/feedback" => "visit-feedback",
    "visits/conversation" => "visit-conversation",
    "visits/chosen_phrases" => "visit-chosen-phrases", # only on the review page
    "visits/study_picks" => "study-picks",             # only on the review page
    "visits/used_phrases" => "visit-used-phrases"      # only on the visit details
  }.freeze

  def perform(visit)
    return unless visit.start_feedback! # another job has it, or it's done

    result = nil
    begin
      result = VisitFeedbackGenerator.call(visit) if transcribed?(visit)
    ensure
      result ? visit.save_feedback!(result) : visit.feedback_failed!
      broadcast(visit)
    end
  end

  private

  # A recording is transcribed once: a retry after the feedback failed reuses its transcript
  def transcribed?(visit)
    return true unless visit.recording.attached? && visit.transcript.nil?

    transcript = RecordingTranscriber.call(visit)
    transcript.nil? ? false : visit.update!(transcript: transcript)
  end

  # Every part of the page that shows the feedback, as it is now
  def broadcast(visit)
    PARTS.each do |partial, id|
      Turbo::StreamsChannel.broadcast_replace_to([visit, :feedback], target: id, partial: partial,
                                                                     locals: { visit: visit })
    end
  end
end
