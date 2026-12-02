class Visit < ApplicationRecord
  belongs_to :user
  belongs_to :place
  # None of these have children of their own, so they can go in one DELETE each
  has_many :phrases, dependent: :delete_all
  has_many :used_phrases, dependent: :delete_all
  has_many :messages, dependent: :delete_all
  enum :status, { active: 0, ready: 1, completed: 2 }
  # "How did it go?" on the review; nil until the visit is reviewed
  enum :rating, { rough: 0, okay: 1, great: 2 }, validate: { allow_nil: true }

  RATING_EMOJIS = { "rough" => "😬", "okay" => "😐", "great" => "😆" }.freeze
  RATING_LABELS = { "rough" => "Nervous", "okay" => "Fine", "great" => "Great" }.freeze

  # The mission bar's steps, in order, one per status. A reviewed visit is no longer a mission.
  MISSION_STEPS = { "active" => "Get ready", "ready" => "Listen", "completed" => "Feedback" }.freeze
  # "Choose 3 phrases to keep": choose at least this many, or none to get the default picks
  MISSION_PHRASE_COUNT = 3
  # Shown until MissionTitleJob has written the mission's own line (or if the AI was unavailable)
  DEFAULT_MISSION_TITLE = "Try out your phrases".freeze

  scope :reviewed, -> { where.not(reviewed_at: nil) }
  scope :unreviewed, -> { where(reviewed_at: nil) }
  # Started with "Choose this place" (User#start_mission!); visits from before the mission bar aren't
  scope :missions, -> { where(mission: true) }

  # Only checked when the user submits the post-visit review
  validates :rating, presence: true, on: :review

  def reviewed?
    reviewed_at.present?
  end

  def rating_emoji
    RATING_EMOJIS[rating]
  end

  def rating_label
    RATING_LABELS[rating]
  end

  # "Get ready", "Listen" or "Feedback"
  def mission_step
    MISSION_STEPS[status]
  end

  def display_mission_title
    mission_title.presence || DEFAULT_MISSION_TITLE
  end

  # "Swap to this place" on another place's page: only while getting ready (afterwards the user has
  # been out to the place, and the visit is theirs to finish)
  def swappable_for?(other_place)
    active? && place_id != other_place.id
  end

  # On the mission's own place page, its phrases can still be changed while getting ready
  def phrases_changeable_at?(other_place)
    mission? && active? && place_id == other_place.id
  end

  # The phrases chosen on the place page for this mission, in the place's conversation order
  def mission_phrases
    phrases.prepped.order(:created_at, :id)
  end

  # The place's starter phrases this mission kept, ticked when the place page is shown again.
  # Kept phrases are copies, so they're matched on their Japanese text (exactly).
  def kept_place_phrase_ids
    place.place_phrases.where(japanese: phrases.prepped.select(:japanese)).pluck(:id)
  end

  # "Update my phrases": the phrases ticked on the place page (PlacePhrase ids; none for the default
  # picks) replace the kept ones, and the mission's line is cleared so MissionTitleJob writes it again.
  # Only while getting ready; returns false otherwise. The lock stops a double tap keeping both sets.
  def change_mission_phrases!(place_phrase_ids)
    with_lock do
      return false unless mission? && active?

      phrases.prepped.delete_all
      keep_place_phrases(place_phrase_ids)
      update!(mission_title: nil)
    end
  end

  # Copies the chosen starter phrases (PlacePhrase ids; others are ignored) onto the visit as its
  # prepped phrases, which the review's "Which phrases did you use?" list offers first. None chosen:
  # the default picks.
  def keep_place_phrases(place_phrase_ids)
    chosen = place_phrase_ids.present? ? place.place_phrases.where(id: place_phrase_ids) : default_place_phrases
    chosen.each do |place_phrase|
      phrases.create!(place_phrase.slice(:japanese, :romaji, :english, :speaker).merge(source: :prepped))
    end
  end

  # The heard phrases added on the review (suggestions and the chat): also on the study list
  def added_phrases
    phrases.heard.order(:created_at)
  end

  # The review page's "Which phrases did you use?" list: this visit's phrases, then the
  # user's phrases from earlier visits here, then the place's starter phrases (PlacePhrase).
  # Each Japanese text appears once (exact match), the first one found winning.
  def review_phrase_choices
    candidates = phrases.order(:created_at).to_a +
                 earlier_phrases_here.order(:created_at).to_a +
                 place.place_phrases.to_a
    seen = Set.new
    candidates.select { |phrase| phrase.japanese.blank? || seen.add?(phrase.japanese) }
  end

  # Saves the rating and the phrases used, all or nothing; puts the visit in the user's
  # history. Returns false if this visit was already reviewed.
  def complete_review!(rating:, used_phrase_ids: [], used_place_phrase_ids: [])
    with_lock do
      return false if reviewed?

      self.rating = rating.presence
      validate!(:review) # check the rating before saving any phrases

      record_used_phrases(used_phrase_ids, used_place_phrase_ids)
      self.reviewed_at = Time.current
      self.status = :completed
      save!(context: :review)
    end
  end

  private

  # For a user who chose no phrases: the place's ordering and choosing-options lines (the heart of
  # the conversation), topped up with its first lines if there aren't enough
  def default_place_phrases
    starters = place.place_phrases.to_a
    (starters.select { |phrase| phrase.ordering? || phrase.details? } + starters).uniq.first(MISSION_PHRASE_COUNT)
  end

  # The user's phrases from their other visits to this place
  def earlier_phrases_here
    Phrase.for_user_at(user, place).where.not(visit_id: id)
  end

  # Copies the ticked phrases' text onto the visit. Only phrases offered in the list count:
  # anything else (other places, other users) is ignored.
  def record_used_phrases(phrase_ids, place_phrase_ids)
    phrase_ids = phrase_ids.map(&:to_i)
    place_phrase_ids = place_phrase_ids.map(&:to_i)
    review_phrase_choices.each do |phrase|
      ticked = phrase.is_a?(PlacePhrase) ? place_phrase_ids : phrase_ids
      next unless ticked.include?(phrase.id)

      used_phrases.create!(phrase.slice(:japanese, :romaji, :english, :speaker))
    end
  end
end
