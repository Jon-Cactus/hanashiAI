# The study list as flashcards, in two modes: "read" (Japanese, romaji and place on the front,
# English on the back) or "listen" (audio and place on the front, everything on the back).
# Both modes share one spaced-repetition schedule.
class StudyController < ApplicationController
  MODES = %w[read listen].freeze

  before_action :set_mode

  # The next due card, answered ✗ or ✓. Once nothing is due, "Keep studying" (?more=1) carries on
  # with cards that aren't due yet, the ones just missed first (Phrase.extra_practice_order).
  def show
    phrases = current_user.study_phrases
    due = phrases.due
    @due_count = due.count
    @total_count = phrases.count
    @more = params[:more].present?
    @card = due.includes(visit: :place).order(:due_at, :id).first
    @card ||= next_extra_card(phrases) if @more
    return if @card

    @next_due_at = phrases.minimum(:due_at)
    @missed_count = phrases.missed.count
  end

  def update
    phrase = current_user.study_phrases.find(params[:id])
    grade = params[:grade].to_s
    return head :unprocessable_entity unless Phrase::GRADES.include?(grade)

    phrase.study!(grade)
    redirect_to study_path(mode: @mode.presence_in(%w[listen]), # read is the default
                           more: params[:more].presence && 1, last: params[:more].presence && phrase.id),
                status: :see_other
  end

  # Warm-up before going to a place: every study card from the user's visits there, due or not,
  # one at a time with a Next button. Doesn't touch the schedule.
  def place
    @place = Place.find(params[:id])
    cards = current_user.study_phrases_at(@place).includes(visit: :place).to_a
    @total_count = cards.size
    @index = Integer(params[:card], exception: false).to_i.clamp(0, [@total_count - 1, 0].max)
    @card = cards[@index]
  end

  private

  # Extra practice never shows the card just answered twice in a row, unless it's the only one
  def next_extra_card(phrases)
    ordered = phrases.includes(visit: :place).extra_practice_order
    last_id = Integer(params[:last], exception: false)
    (last_id && ordered.where.not(id: last_id).first) || ordered.first
  end

  def set_mode
    @mode = MODES.include?(params[:mode]) ? params[:mode] : "read"
  end
end
