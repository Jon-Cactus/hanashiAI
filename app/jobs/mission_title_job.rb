# Writes a new mission's line ("Order a hot coffee to go") in the background (enqueued by
# "Choose this place", and again whenever the mission's phrases change), then swaps it into the
# mission bar, or the mission page, if one is open.
# If the AI is unavailable the mission keeps Visit::DEFAULT_MISSION_TITLE.
class MissionTitleJob < ApplicationJob
  queue_as :default
  # The user swapped place (deleting the visit) before the job ran
  discard_on ActiveJob::DeserializationError

  # phrase_ids: the mission's phrases (Visit#mission_phrases ids) when they were changed on the place
  # page. Each tap there saves and enqueues a job, so only the job for the latest phrases writes the
  # line: the others skip, before asking the AI or, if the phrases changed meanwhile, after.
  def perform(visit, phrase_ids = nil)
    return if visit.mission_title.present? || superseded?(visit, phrase_ids)

    title = MissionTitleGenerator.call(visit)
    return if title.nil? || superseded?(visit, phrase_ids)

    visit.update!(mission_title: title)
    # Every .mission-title on the page: the bar, or the mission page's header
    Turbo::StreamsChannel.broadcast_update_to(
      [visit, :mission], targets: ".mission-title", html: ERB::Util.html_escape(title)
    )
  end

  private

  def superseded?(visit, phrase_ids)
    phrase_ids && visit.mission_phrases.ids != phrase_ids
  end
end
