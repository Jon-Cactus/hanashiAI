class Visit < ApplicationRecord
  include MissionPhrases # the phrases chosen on the place page
  include PracticeChat   # "Practice with AI", never left without a first line
  include VisitFeedback  # the listening page's recording and the AI's feedback on the review

  belongs_to :user
  belongs_to :place
  # None of these have children of their own, so they can go in one DELETE each. Phrases added to the
  # study list on the visit stay on it: they keep their place, without the visit (keep_study_list).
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

  before_destroy :keep_study_list, prepend: true # before has_many's delete_all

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

  # The phrases added to the study list from this visit's pages (its practice, mission, review and details)
  def added_phrases
    phrases.added.order(:created_at)
  end

  # Saves "How did it go?" and puts the visit in the user's history. The phrases used come from
  # the recording (VisitFeedback#save_feedback!), not from the review. Returns false if this visit
  # was already reviewed.
  def complete_review!(rating:)
    with_lock do
      return false if reviewed?

      self.rating = rating.presence
      validate!(:review) # before reviewed_at is set, so a page re-showing the form doesn't see it reviewed
      self.reviewed_at = Time.current
      self.status = :completed
      save!(context: :review)
    end
  end

  private

  # "Swap place" deletes a mission still getting ready, but not the study cards added while on it
  def keep_study_list
    phrases.added.update_all(visit_id: nil)
  end
end
