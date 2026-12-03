# The practice chat ("Practice with AI": visits#show while getting ready): the staff's lines and the
# traveller's replies (prep messages), written by PracticeMessageJob. It's never left empty: whoever
# needs a first line (a new mission, a restart, a page view of an empty chat) claims practice_starting_since,
# so one job writes it, and the claim is let go when the line is saved or the AI fails, so the next page
# view (or its "Try again") asks again.
module PracticeChat
  extend ActiveSupport::Concern

  # A first line not written by then is assumed lost (its job died), and the next page view asks again.
  # A slow job that does finish after all only writes its line if the chat is still empty.
  FIRST_LINE_TIMEOUT = 1.minute

  def practice_starting?
    practice_starting_since.present? && practice_starting_since > FIRST_LINE_TIMEOUT.ago
  end

  # Enqueues PracticeMessageJob for the first line unless the chat has one or a job is writing it.
  # The claim is one conditional UPDATE (not kept on this object), so two page views at once start one job.
  def start_practice_later
    return if messages.prep.exists? || practice_starting?

    claimed = Visit.where(id: id)
                   .where("practice_starting_since IS NULL OR practice_starting_since <= ?", FIRST_LINE_TIMEOUT.ago)
                   .update_all(practice_starting_since: Time.current)
    PracticeMessageJob.perform_later(self) if claimed == 1
  end

  # The mission's phrases changed (PracticeMessageJob, once the taps settle): the practice chat and its
  # 3 choices start over, so the conversation can lead to the new phrases from the first line, which the
  # restarting job claims. What was typed into "Something else?" (wish messages) stays, for the feedback.
  def restart_practice!
    transaction do
      messages.prep.delete_all
      update!(prep: {}, practice_starting_since: Time.current)
    end
  end
end
