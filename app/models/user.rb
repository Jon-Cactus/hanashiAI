class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable
  has_many :visits, dependent: :destroy
  # Their study list and missions' phrases. After the visits: deleting a visit keeps its study-list phrases
  has_many :phrases, dependent: :delete_all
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

  # Study cards from one place, oldest first (the place page's "Practise these")
  def study_phrases_at(place)
    study_phrases.where(place_id: place.id).order(:created_at, :id)
  end

  # Every "add to study list" comes here (the study button, and the review chat's RecordPhraseTool). A phrase
  # already on the list (its exact Japanese) isn't added again: that one is returned. Otherwise it's saved on
  # the place (and the visit it was seen on, if any), and the AI fills in a missing romaji or English after.
  # text: japanese, and optionally romaji, english and speaker (staff if not given).
  # Returns the phrase; one that couldn't be saved has errors.
  def add_to_study_list(place:, visit: nil, source: :saved, **text)
    text.assert_valid_keys(:japanese, :romaji, :english, :speaker)
    japanese = text[:japanese].to_s.strip
    phrase = with_lock do # a double tap adds it once
      existing = phrases.added.find_by(japanese: japanese) if japanese.present?
      existing || phrases.create(source: source, speaker: text[:speaker] || :staff, place: visit&.place || place,
                                 visit: visit, japanese: japanese, romaji: text[:romaji].to_s.strip.presence,
                                 english: text[:english].to_s.strip.presence)
    end
    PhraseTranslationJob.perform_later(phrase, fill_only: true) if phrase.previously_new_record? && phrase.incomplete?
    phrase
  end
end
