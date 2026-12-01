class AddNotesToVisits < ActiveRecord::Migration[8.1]
  def change
    add_column :visits, :notes, :text
  end
end
