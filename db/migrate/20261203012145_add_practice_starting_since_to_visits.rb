class AddPracticeStartingSinceToVisits < ActiveRecord::Migration[8.1]
  def change
    add_column :visits, :practice_starting_since, :datetime
  end
end
