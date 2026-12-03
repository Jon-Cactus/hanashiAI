require "digest"

# The study button: the same on every phrase in the app, wherever it shows (phrases/_study_button)
module StudyListHelper
  # A phrase's study button: "add to your study list", or that it's on it already. Its text (japanese, romaji,
  # english) and speaker come from a PlacePhrase, Phrase or UsedPhrase, or are given (chat lines, the feedback's
  # lines). user: whose study list it shows; nil in a broadcast to everyone at a place, when it always offers to
  # add (adding a phrase that's already on the list just shows it's there). Nothing for a phrase without Japanese.
  def study_button(phrase = nil, place:, user:, visit: nil, **text)
    text.assert_valid_keys(:japanese, :romaji, :english, :speaker)
    text = { japanese: phrase&.japanese, romaji: phrase&.romaji, english: phrase&.english,
             speaker: phrase&.speaker }.merge(text)
    return if text[:japanese].blank?

    text[:speaker] = text[:speaker].presence || "staff"
    render "phrases/study_button", **text, place: place, visit: visit,
                                           on_list: study_listed?(user, text[:japanese])
  end

  # The class on every study button for this Japanese (exact text), so adding it from one flips them all
  # (phrases/create.turbo_stream). A digest, as the text can be anything.
  def study_key(japanese)
    "study-#{Digest::SHA256.hexdigest(japanese.to_s.strip).first(16)}"
  end

  private

  # Exact match on the Japanese, like User#add_to_study_list. One query per page and user, for all its buttons.
  def study_listed?(user, japanese)
    return false unless user

    @study_listed ||= {}
    @study_listed[user.id] ||= user.phrases.added.where.not(japanese: [nil, ""]).distinct.pluck(:japanese).to_set
    @study_listed[user.id].include?(japanese.to_s.strip)
  end
end
