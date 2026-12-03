# "+" on a practice chat bubble: the line becomes one of the mission's phrases
# (the visit's "prepped" phrases, shown under "Your phrases" on the mission page)
class PracticePhrasesController < ApplicationController
  def create
    @visit = current_user.visits.find(params[:visit_id]) # other people's visits are a 404
    @message = @visit.messages.find(params[:message_id])

    # Not twice (tapping + again), and never a line that's off topic for this shop
    already_added = @visit.phrases.prepped.exists?(japanese: @message.content)
    add_phrase unless already_added || @message.off_topic?

    respond_to do |format|
      format.turbo_stream # renders app/views/practice_phrases/create.turbo_stream.erb (+ becomes ✓)
      format.html { redirect_to visit_path(@visit) }
    end
  end

  private

  def add_phrase
    phrase = Phrase.new(japanese: @message.content, english: @message.translation, source: :prepped)
    phrase.visit = @visit
    phrase.speaker = @message.role == "assistant" ? :staff : :customer

    # The AI fills in the missing lines (romaji, and English or Japanese) right away,
    # so the phrase is complete on the mission page
    PhraseTranslationJob.perform_now(phrase) if phrase.save
  end
end
