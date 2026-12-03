class AddOffTopicToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :off_topic, :boolean, default: false, null: false
  end
end
