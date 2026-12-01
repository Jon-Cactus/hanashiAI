# The review is now one emoji choice (rough / okay / great) instead of two 1-5 scales and XP.
class ReplaceVisitXpWithRating < ActiveRecord::Migration[8.1]
  def up
    add_column :visits, :rating, :integer
    add_column :visits, :reviewed_at, :datetime
    add_index :visits, %i[user_id reviewed_at]

    # Reviewed visits were the ones that had been awarded XP: 1-2 -> rough, 3 -> okay, 4-5 -> great
    execute <<~SQL
      UPDATE visits
      SET rating = CASE WHEN self_rating <= 2 THEN 0 WHEN self_rating = 3 THEN 1 ELSE 2 END,
          reviewed_at = updated_at
      WHERE experience_awarded IS NOT NULL
    SQL

    remove_column :visits, :self_rating
    remove_column :visits, :confidence
    remove_column :visits, :experience_awarded
  end

  def down
    add_column :visits, :self_rating, :integer, default: 0
    add_column :visits, :confidence, :integer
    add_column :visits, :experience_awarded, :integer
    remove_index :visits, %i[user_id reviewed_at]
    remove_column :visits, :reviewed_at
    remove_column :visits, :rating
  end
end
