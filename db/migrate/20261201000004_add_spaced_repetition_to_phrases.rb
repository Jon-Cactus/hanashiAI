# The study list is a spaced-repetition flashcard deck of the user's heard phrases;
# memorizing (and its XP) is replaced by scheduling.
class AddSpacedRepetitionToPhrases < ActiveRecord::Migration[8.1]
  def change
    remove_column :phrases, :status, :integer, default: 0, null: false
    remove_column :phrases, :memorized_at, :datetime

    # New cards (and existing ones) are due straight away
    add_column :phrases, :due_at, :datetime, null: false, default: -> { "CURRENT_TIMESTAMP" }
    add_column :phrases, :interval_days, :integer, null: false, default: 0
    add_column :phrases, :ease, :float, null: false, default: 2.5
    add_index :phrases, :due_at
  end
end
