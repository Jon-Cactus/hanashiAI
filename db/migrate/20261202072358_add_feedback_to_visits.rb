# The listening page's recording (an Active Storage attachment) is transcribed and, with the rest of the
# visit (chosen phrases, practice chat), turned into the AI's feedback on the review page.
class AddFeedbackToVisits < ActiveRecord::Migration[8.1]
  def change
    # nil for visits finished before feedback existed; then pending → processing → ready / failed
    add_column :visits, :feedback_status, :integer
    add_column :visits, :feedback, :jsonb
    # The recording's text as transcribed, kept so a retry doesn't transcribe it again
    add_column :visits, :transcript, :text
  end
end
