# A phrase the user ticked as used on a visit's review: a copy of its text, since the ticked
# phrase may be a shared PlacePhrase (which can be regenerated) or a phrase from another visit.
class UsedPhrase < ApplicationRecord
  belongs_to :visit

  enum :speaker, { customer: 0, staff: 1 }
end
