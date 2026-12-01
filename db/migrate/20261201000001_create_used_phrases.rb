# Phrases ticked as "used" on the review. A copy of the text, not a link: the ticked phrase may be
# the user's own Phrase or a shared PlacePhrase, and PlacePhrases can be regenerated (deleted).
class CreateUsedPhrases < ActiveRecord::Migration[8.1]
  def up
    create_table :used_phrases do |t|
      t.references :visit, null: false, foreign_key: true
      t.string :japanese
      t.string :romaji
      t.string :english
      t.integer :speaker, default: 0, null: false
      t.timestamps
    end

    # The old phrases.used flag only ever marked a visit's own phrases
    execute <<~SQL
      INSERT INTO used_phrases (visit_id, japanese, romaji, english, speaker, created_at, updated_at)
      SELECT visit_id, japanese, romaji, english, speaker, NOW(), NOW() FROM phrases WHERE used
    SQL
    remove_column :phrases, :used
  end

  def down
    add_column :phrases, :used, :boolean, default: false, null: false
    drop_table :used_phrases
  end
end
