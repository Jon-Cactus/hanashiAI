class AddMissionTitleToVisits < ActiveRecord::Migration[8.1]
  def change
    add_column :visits, :mission_title, :string
  end
end
