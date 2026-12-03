# A phrase can go on the study list from anywhere it shows, including a place's starter phrases before any
# visit there: phrases now belong to their user and place directly, and the visit they came from is optional.
class AddUserAndPlaceToPhrases < ActiveRecord::Migration[8.1]
  def up
    add_reference :phrases, :user, foreign_key: true
    add_reference :phrases, :place, foreign_key: true
    execute <<~SQL.squish
      UPDATE phrases SET user_id = visits.user_id, place_id = visits.place_id
      FROM visits WHERE visits.id = phrases.visit_id
    SQL
    change_column_null :phrases, :user_id, false
    change_column_null :phrases, :place_id, false
    change_column_null :phrases, :visit_id, true
  end

  def down
    execute "DELETE FROM phrases WHERE visit_id IS NULL"
    change_column_null :phrases, :visit_id, false
    remove_reference :phrases, :place, foreign_key: true
    remove_reference :phrases, :user, foreign_key: true
  end
end
