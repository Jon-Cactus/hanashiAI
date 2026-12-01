class Phrase < ApplicationRecord
  belongs_to :visit
  delegate :user, :place, to: :visit

  enum :source, { prepped: 0, heard: 1, manual: 2 }
  enum :speaker, { customer: 0, staff: 1 } # heard phrases are staff lines

  # A user's own phrases from all their visits to a place: private to them
  scope :for_user_at, ->(user, place) { joins(:visit).where(visits: { user_id: user.id, place_id: place.id }) }
  scope :due, -> { where(due_at: ..Time.current) }

  validate :requires_some_text
  validates :japanese, :romaji, :english, length: { maximum: 200 }

  # Answers to a flashcard, worst to best
  GRADES = %w[again hard good easy].freeze
  MIN_EASE = 1.3
  RELEARN_DELAY = 10.minutes # "again" shows the card later in the same session

  # The study list: phrases the user added on their reviews (suggestions and the chat both save
  # "heard" phrases). The same Japanese added on several visits is one card: the first one added.
  def self.study_list_for(user)
    firsts = heard.joins(:visit).where(visits: { user_id: user.id })
                  .select("DISTINCT ON (COALESCE(NULLIF(phrases.japanese, ''), phrases.id::text)) phrases.id")
                  .order(Arel.sql("COALESCE(NULLIF(phrases.japanese, ''), phrases.id::text), phrases.created_at, " \
                                  "phrases.id"))
    where(id: firsts)
  end

  # Records a flashcard answer and schedules the next showing (simplified SM-2)
  def study!(grade)
    interval, new_ease = schedule_for(grade)
    update!(interval_days: interval, ease: new_ease,
            due_at: interval.zero? ? RELEARN_DELAY.from_now : interval.days.from_now)
  end

  # [interval in days, ease] after answering with grade; interval 0 means "again soon"
  def schedule_for(grade)
    case grade.to_s
    when "again" then [0, [ease - 0.2, MIN_EASE].max]
    when "hard"  then [grow(1.2, first: 1), [ease - 0.15, MIN_EASE].max]
    when "good"  then [grow(ease, first: 1), ease]
    when "easy"  then [grow(ease * 1.3, first: 4), ease + 0.15]
    else raise ArgumentError, "unknown grade: #{grade.inspect}"
    end
  end

  private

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
