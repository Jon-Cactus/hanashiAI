# The mission bar (shared/_mission_bar), at the bottom of every page for signed-in users, and the
# pages it opens: the mission page while getting ready, the listening page, then the review.
module MissionHelper
  # Hidden on the pages that are the mission bar opened up (they set content_for :hide_mission_bar)
  def mission_bar?
    user_signed_in? && !content_for?(:hide_mission_bar)
  end

  # Where the bar's Open button goes for the mission's step
  def mission_page_path(visit)
    return visit_path(visit) if visit.reviewed?

    case visit.status
    when "active" then mission_visit_path(visit)
    when "ready" then visit_path(visit) # the listening page
    else review_visit_path(visit)
    end
  end

  # On the review page of the current mission the bar's "Finish" submits the review, standing
  # in for the page's own "Done" button (visits/_review_actions)
  def finish_in_mission_bar?(visit)
    visit.completed? && !visit.reviewed? && visit == current_mission
  end

  # [label, :done / :current / :todo] for each step of the mission bar's step tracker
  def mission_steps(visit)
    current = Visit::MISSION_STEPS.keys.index(visit.status)
    Visit::MISSION_STEPS.values.each_with_index.map do |label, index|
      state = if index < current then :done
              elsif index == current then :current
              else :todo
              end
      [label, state]
    end
  end
end
