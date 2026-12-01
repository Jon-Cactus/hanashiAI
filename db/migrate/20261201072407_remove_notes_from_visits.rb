class RemoveNotesFromVisits < ActiveRecord::Migration[8.1]
  def change
    remove_column :visits, :notes, :text
  end
end
