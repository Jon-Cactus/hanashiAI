# After "+" on a practice chat bubble: the AI fills in the phrase's Japanese, romaji and English,
# so the mission page shows all three lines (chat messages only have the Japanese and the English).
# fill_only (a phrase added to the study list, User#add_to_study_list): only the lines it's missing, so its
# Japanese stays exactly as it was shown (the study button matches on it).
class PhraseTranslationJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError # the phrase was removed before the AI got to it

  def perform(phrase, fill_only: false)
    response = RubyLLM.chat.ask(prompt(phrase))
    answer = JSON.parse(response.content)
    return unless answer.is_a?(Hash)

    answer = answer.slice("japanese", "romaji", "english")
    answer = answer.select { |line, _| phrase[line].blank? } if fill_only
    phrase.update(answer)
  rescue JSON::ParserError, RubyLLM::Error
    nil # the AI failed: the phrase keeps what the chat bubble had
  end

  private

  def prompt(phrase)
    <<~PROMPT
      Someone in a shop in Japan said this line (it may be in Japanese or in English): "#{phrase.japanese}"
      Answer with JSON only (no Markdown, no ```), in this exact format:
      { "japanese": "...", "romaji": "...", "english": "..." }
      japanese: the natural Japanese line. romaji: how to read it. english: what it means.
    PROMPT
  end
end
