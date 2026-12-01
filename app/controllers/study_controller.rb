# The study list: one due flashcard at a time (Japanese, romaji and place on the front,
# English on the back), graded again / hard / good / easy.
class StudyController < ApplicationController
  def show
    phrases = current_user.study_phrases
    due = phrases.due
    @due_count = due.count
    @total_count = phrases.count
    @card = due.includes(visit: :place).order(:due_at, :id).first
    @next_due_at = phrases.minimum(:due_at) unless @card
  end

  def update
    phrase = current_user.study_phrases.find(params[:id])
    grade = params[:grade].to_s
    return head :unprocessable_entity unless Phrase::GRADES.include?(grade)

    phrase.study!(grade)
    redirect_to study_path, status: :see_other
  end
end
