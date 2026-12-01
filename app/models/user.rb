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

  def study_phrases
    Phrase.study_list_for(self)
  end
end
