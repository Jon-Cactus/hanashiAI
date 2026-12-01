# Flashcards are answered with ✗ (forgot) or ✓ (knew): keep a tally of each per card
class AddAnswerCountsToPhrases < ActiveRecord::Migration[8.1]
  def change
    add_column :phrases, :knew_count, :integer, default: 0, null: false
    add_column :phrases, :forgot_count, :integer, default: 0, null: false
  end
end
