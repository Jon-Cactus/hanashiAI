# After "+" on a practice chat bubble: the AI fills in the phrase's Japanese, romaji and English,
# so the mission page shows all three lines (chat messages only have the Japanese and the English)
class PhraseTranslationJob < ApplicationJob
  queue_as :default

  def perform(phrase)
    response = RubyLLM.chat.ask(prompt(phrase))
    answer = JSON.parse(response.content)
    phrase.update(japanese: answer["japanese"], romaji: answer["romaji"], english: answer["english"])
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
