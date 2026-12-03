class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable
  has_many :visits, dependent: :destroy
  # allow_nil: users loaded from the DB have no plain-text password, and must still be saveable
  validates :password, length: { minimum: 6 }, allow_nil: true

  # Reviewed visits grouped by place, the place visited most recently first,
  # each group newest first: { place => [visit, ...] }
  def visit_history
    visits.reviewed.includes(:place).order(reviewed_at: :desc, id: :desc).group_by(&:place)
  end

  # The mission in the mission bar: the latest mission not reviewed yet (Get ready, Listen or
  # Feedback), or nil. Unreviewed visits from before the mission bar never show up here.
  def current_mission
    visits.missions.unreviewed.includes(:place).order(created_at: :desc, id: :desc).first
  end

  # "Choose this place": starts a mission at the place with the chosen starter phrases (PlacePhrase
  # ids) and own added phrases there (Phrase ids); none for the default picks. Already on a mission:
  # with swap ("Swap to this place"), a mission still getting ready elsewhere is deleted and replaced;
  # otherwise nothing is started and it returns nil. The lock stops a double tap starting two.
  def start_mission!(place, place_phrase_ids = [], own_phrase_ids: [], swap: false)
    with_lock do
      current = current_mission
      next if current && !(swap && current.swappable_for?(place))

      current&.destroy
      visit = visits.create!(place: place, mission: true)
      visit.keep_place_phrases(place_phrase_ids, own_phrase_ids)
      visit
    end
  end

  def study_phrases
    Phrase.study_list_for(self)
  end

  # Study cards from the user's visits to one place, oldest first (the place page's "Practise these")
  def study_phrases_at(place)
    study_phrases.joins(:visit).where(visits: { place_id: place.id }).order(:created_at, :id)
  end
end
