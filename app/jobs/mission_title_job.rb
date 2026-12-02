# Writes a new mission's line ("Order a hot coffee to go") in the background (enqueued by
# "Choose this place"), then swaps it into the mission bar, or the mission page, if one is open.
# If the AI is unavailable the mission keeps Visit::DEFAULT_MISSION_TITLE.
class MissionTitleJob < ApplicationJob
  queue_as :default
  # The user swapped place (deleting the visit) before the job ran
  discard_on ActiveJob::DeserializationError

  def perform(visit)
    return if visit.mission_title.present?

    title = MissionTitleGenerator.call(visit)
    return unless title

    visit.update!(mission_title: title)
    # Every .mission-title on the page: the bar, or the mission page's header
    Turbo::StreamsChannel.broadcast_update_to(
      [visit, :mission], targets: ".mission-title", html: ERB::Util.html_escape(title)
    )
  end
end
