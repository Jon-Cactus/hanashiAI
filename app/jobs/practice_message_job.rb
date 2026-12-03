class PracticeMessageJob < ApplicationJob
  include PracticePrompts

  queue_as :default
  # The user swapped place (deleting the visit) before the job ran
  discard_on ActiveJob::DeserializationError

  def perform(visit, wish = nil)
    @visit = visit
    @wish = wish

    @ruby_llm_chat = RubyLLM.chat
    build_conversation_history
    response = @ruby_llm_chat.with_instructions(instructions).complete
    answer = JSON.parse(response.content)
    handle_answer(answer)
  rescue JSON::ParserError, RubyLLM::Error
    broadcast_error
  end

  private

  def instructions
    category = Place::CATEGORIES[@visit.place.category] || @visit.place.category
    shop = "The shop: #{@visit.place.name} (#{category}). #{@visit.place.description}"
    "#{SYSTEM_PROMPT}\n#{shop}\n#{place_phrases_text}"
  end

  def build_conversation_history
    @ruby_llm_chat.add_message(role: "user", content: "(The customer comes to you.)")
    @visit.messages.prep.order(:id).each do |message|
      @ruby_llm_chat.add_message(role: message.role, content: message.content)
    end
    @ruby_llm_chat.add_message(role: "user", content: "(The customer wants to say: #{@wish})") if @wish
  end

  def broadcast_remove_typing
    Turbo::StreamsChannel.broadcast_remove_to([@visit, :practice_chat], target: "practice-typing")
  end

  def save_answer(answer)
    @visit.update(prep: { "choices" => answer["choices"] })
    Message.create(role: "assistant", content: answer["staff_japanese"],
                   translation: answer["staff_english"], off_topic: answer["off_topic"] == true,
                   purpose: :prep, visit: @visit)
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

  def broadcast_error
    broadcast_remove_typing
    Turbo::StreamsChannel.broadcast_update_to(
      [@visit, :practice_chat], target: "practice-choices",
                                html: "<p>The AI couldn't answer. Please reload the page and try again.</p>"
    )
  end

  def place_phrases_text
    phrases = @visit.place.place_phrases
    return "" if phrases.empty?

    lines = phrases.map do |phrase|
      "- #{phrase.speaker} (#{phrase.stage}): #{phrase.japanese} | #{phrase.romaji} | #{phrase.english}"
    end
    "#{PHRASES_RULES}\n#{lines.join("\n")}"
  end

  # A wish only changes the 3 choices; a normal turn adds the staff's new line too
  def handle_answer(answer)
    if @wish
      update_choices(answer["choices"])
    else
      refresh_customer_bubble(answer["off_topic"])
      assistant_message = save_answer(answer)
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

  def refresh_customer_bubble(off_topic)
    message = @visit.messages.prep.where(role: "user").order(:id).last
    return if message.nil?

    message.update(off_topic: true) if off_topic
    Turbo::StreamsChannel.broadcast_replace_to(
      [@visit, :practice_chat], target: "message_#{message.id}",
                                partial: "messages/message", locals: { message: message }
    )
  end
end
