class PracticeMessageJob < ApplicationJob
  # The AI's answer is JSON, but not what the page needs (the staff's line and a list of choices)
  class MalformedAnswer < StandardError; end

  # The AI unavailable, or an answer that can't be shown or saved: the page says so (with "Try again" for
  # a first line), never a chat left waiting
  FAILURES = [JSON::ParserError, MalformedAnswer, RubyLLM::Error, Faraday::Error,
              ActiveRecord::RecordInvalid].freeze

  queue_as :default
  # The user swapped place (deleting the visit) before the job ran
  discard_on ActiveJob::DeserializationError

  # restart_for: the mission's phrase ids after a change on the place page (MissionPhrasesController):
  # the practice starts over with a first line for them. Each tap there enqueues one, so only the job
  # for the latest phrases restarts the chat: the others skip, before asking the AI or, if the phrases
  # changed meanwhile, after (a later job has restarted it already).
  def perform(visit, wish = nil, restart_for: nil)
    @visit = visit
    @wish = wish
    @restart_for = restart_for
    return if superseded?

    restart_practice if restart_for
    response = chat_with_history.with_instructions(PracticeInstructions.for(@visit)).complete
    handle_answer(parse(response.content)) unless superseded?
  rescue *FAILURES
    broadcast_error
  end

  private

  # A restart for phrases changed again since, or for a mission already out listening (its practice
  # is part of the feedback now)
  def superseded?
    @restart_for && !(@visit.reload.active? && @visit.mission_phrases.ids == @restart_for)
  end

  # An open practice page starts over too: just the typing bubble until the first line, no choices
  def restart_practice
    @visit.restart_practice!
    Turbo::StreamsChannel.broadcast_update_to(
      [@visit, :practice_chat], target: "practice-messages", partial: "messages/typing"
    )
    Turbo::StreamsChannel.broadcast_update_to([@visit, :practice_chat], target: "practice-choices", html: "")
  end

  # Remembers the last line the AI sees, so its answer goes only into that chat (save_answer)
  def chat_with_history
    history = @visit.messages.prep.order(:id).to_a
    @last_seen_id = history.last&.id
    @first_line = history.empty? && @wish.nil?
    chat = RubyLLM.chat
    chat.add_message(role: "user", content: "(The customer comes to you.)")
    history.each { |message| chat.add_message(role: message.role, content: message.content) }
    chat.add_message(role: "user", content: "(The customer wants to say: #{@wish})") if @wish
    chat
  end

  # The AI's output is untrusted: the page needs a list of choices and, except for a wish, the staff's line
  def parse(content)
    answer = JSON.parse(content)
    raise MalformedAnswer unless answer.is_a?(Hash) && answer["choices"].is_a?(Array) &&
                                 answer["choices"].all?(Hash) && (@wish || answer["staff_japanese"].is_a?(String))

    answer
  end

  def broadcast_remove_typing
    Turbo::StreamsChannel.broadcast_remove_to([@visit, :practice_chat], target: "practice-typing")
  end

  # Only if the chat hasn't moved on while the AI wrote (nil otherwise): another job answered first (two
  # first lines asked for at once, or two replies sent quickly), or the chat restarted for new phrases.
  # A first line lets go of the claim (PracticeChat).
  def save_answer(answer)
    @visit.with_lock do
      return unless @visit.messages.prep.maximum(:id) == @last_seen_id

      @visit.update!(prep: { "choices" => answer["choices"] }, practice_starting_since: nil)
      @visit.messages.prep.create!(role: "assistant", content: answer["staff_japanese"],
                                   translation: answer["staff_english"], off_topic: answer["off_topic"] == true)
    end
  end

  def broadcast_answer(assistant_message, choices)
    broadcast_remove_typing
    Turbo::StreamsChannel.broadcast_append_to(
      [@visit, :practice_chat], target: "practice-messages",
                                partial: "messages/message", locals: { message: assistant_message }
    )
    Turbo::StreamsChannel.broadcast_update_to(
      [@visit, :practice_chat], target: "practice-choices",
                                partial: "messages/choices", locals: { visit: @visit, choices: choices }
    )
  end

  def prepare_audio(answer)
    TtsCacheJob.perform_later(answer["staff_japanese"])
    answer["choices"].each do |choice|
      TtsCacheJob.perform_later(choice["japanese"])
    end
  end

  # A first line that failed lets go of its claim, so "Try again" (the page again) asks for another
  def broadcast_error
    @visit.update_column(:practice_starting_since, nil) if @first_line
    broadcast_remove_typing
    Turbo::StreamsChannel.broadcast_update_to(
      [@visit, :practice_chat], target: "practice-choices",
                                partial: "messages/practice_error", locals: { visit: @visit, first_line: @first_line }
    )
  end

  # A wish only changes the 3 choices; a normal turn adds the staff's new line too
  def handle_answer(answer)
    if @wish
      update_choices(answer["choices"])
    else
      assistant_message = save_answer(answer)
      return unless assistant_message # the chat moved on: the answer that got there first is shown

      # The customer's bubble gets its "+" back, unless the AI said it's off topic (Message#refresh_after_answer)
      @visit.messages.prep.where(role: "user").order(:id).last&.refresh_after_answer(answer["off_topic"])
      broadcast_answer(assistant_message, answer["choices"])
    end
    prepare_audio(answer)
  end

  def update_choices(choices)
    @visit.update(prep: { "choices" => choices })
    Turbo::StreamsChannel.broadcast_update_to(
      [@visit, :practice_chat], target: "practice-choices",
                                partial: "messages/choices", locals: { visit: @visit, choices: choices }
    )
  end
end
