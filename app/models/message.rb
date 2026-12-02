class Message < ApplicationRecord
  belongs_to :visit

  # prep = "Prepare with AI" before the visit; review = post-visit phrase finder.
  # Each chat only sends its own messages to the AI.
  # wish = what the user typed in English into the practice page's "Something else?" input: not part of
  # either chat, but kept for the visit's feedback (VisitFeedbackGenerator) and shown on the review.
  enum :purpose, { prep: 0, review: 1, wish: 2 }

  ROLES = %w[user assistant].freeze
  MAX_LENGTH = 2000
  validates :role, inclusion: { in: ROLES }
  validates :content, presence: true, length: { maximum: MAX_LENGTH }
end
