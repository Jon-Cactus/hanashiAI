class RemoveLevelsAndExperience < ActiveRecord::Migration[8.1]
  def change
    remove_column :users, :level, :integer, default: 1, null: false
    remove_column :users, :experience, :integer, default: 0, null: false
    remove_column :places, :minimum_level, :integer
  end
end
