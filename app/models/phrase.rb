# A phrase that's private to its user: a mission's copy of a chosen phrase (prepped), or one on their study list
# (every other source). It belongs to the place it's from, and to the visit it came from, if any: a starter
# phrase added from the place page has none.
class Phrase < ApplicationRecord
  belongs_to :user
  belongs_to :place
  belongs_to :visit, optional: true

  # prepped: a mission's copy of a chosen phrase. heard: worked out with the review's "what did you hear?"
  # chat. manual: typed in. saved: added with the study button (phrases/_study_button), wherever a phrase shows.
  enum :source, { prepped: 0, heard: 1, manual: 2, saved: 3 }
  enum :speaker, { customer: 0, staff: 1 }

  # A phrase made on a visit belongs to that visit's user and place
  before_validation :take_user_and_place_from_visit

  # A user's own phrases from a place: private to them
  scope :for_user_at, ->(user, place) { where(user_id: user.id, place_id: place.id) }
  # Phrases the user added themselves, all on their study list: not the copies a mission keeps
  scope :added, -> { where.not(source: :prepped) }
  scope :due, -> { where(due_at: ..Time.current) }
  # Cards answered ✗ last time (new cards are due straight away, so once nothing is due these are the misses)
  scope :missed, -> { where(interval_days: 0) }
  # "Keep studying" after the due cards: the cards just missed first, then the ones with the lowest
  # ease (missed most over time), then the soonest due
  scope :extra_practice_order, lambda {
    order(Arel.sql("phrases.interval_days = 0 DESC"), :ease, :due_at, :id)
  }

  validate :requires_some_text
  validates :japanese, :romaji, :english, length: { maximum: 200 }

  # Answers to a flashcard: ✗ (didn't know it) or ✓ (knew it)
  GRADES = %w[forgot knew].freeze
  MIN_EASE = 1.3
  MAX_EASE = 3.0
  RELEARN_DELAY = 10.minutes # ✗ shows the card again later in the same session

  # The study list: the phrases the user added, from anywhere. The same Japanese added more than once is one
  # card: the first one added.
  def self.study_list_for(user)
    firsts = added.where(user_id: user.id)
                  .select("DISTINCT ON (COALESCE(NULLIF(phrases.japanese, ''), phrases.id::text)) phrases.id")
                  .order(Arel.sql("COALESCE(NULLIF(phrases.japanese, ''), phrases.id::text), phrases.created_at, " \
                                  "phrases.id"))
    where(id: firsts)
  end

  # Missing a line the AI can fill in from the Japanese (PhraseTranslationJob)
  def incomplete?
    japanese.present? && (romaji.blank? || english.blank?)
  end

  # Records a flashcard answer, counts it and schedules the next showing (simplified SM-2)
  def study!(grade)
    interval, new_ease = schedule_for(grade)
    counter = grade.to_s == "knew" ? :knew_count : :forgot_count
    update!(interval_days: interval, ease: new_ease, counter => self[counter] + 1,
            due_at: interval.zero? ? RELEARN_DELAY.from_now : interval.days.from_now)
  end

  # [interval in days, ease] after answering with grade; interval 0 means "again soon".
  # Ease carries the card's history: every ✓ raises it (each gap grows faster, so the card comes
  # round less often), every ✗ lowers it more (the card comes back in 10 minutes, then climbs
  # back from 1 day, more slowly).
  def schedule_for(grade)
    case grade.to_s
    when "forgot" then [0, [ease - 0.2, MIN_EASE].max]
    when "knew"   then [grow(ease, first: 1), [ease + 0.1, MAX_EASE].min]
    else raise ArgumentError, "unknown grade: #{grade.inspect}"
    end
  end

  private

  def take_user_and_place_from_visit
    return unless visit

    self.user ||= visit.user
    self.place ||= visit.place
  end

  # A card's interval always grows on a pass, starting at `first` days for a new card
  def grow(factor, first:)
    return first if interval_days.zero?

    [(interval_days * factor).round, interval_days + 1].max
  end

  # Someone who half-heard a phrase may only manage the romaji or a guess at the English
  def requires_some_text
    return if [japanese, romaji, english].any?(&:present?)

    errors.add(:base, "Please enter the phrase in Japanese, romaji or English")
  end
end
