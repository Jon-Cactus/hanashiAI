# Writes the feedback on a visit for the review page, from everything the user did: the phrases they
# chose, the practice chat with the AI (and what they typed there in English), and the real conversation
# (the recording's transcript, when they recorded one). Run by VisitFeedbackJob, after RecordingTranscriber.
#
#   VisitFeedbackGenerator.call(visit)
#   # => { summary: "...", went_well: ["..."], to_improve: ["..."],
#   #      conversation: [{ speaker: "staff", japanese:, english: }, ...],  # the recording, turn by turn
#   #      phrases_used: [{ japanese:, romaji:, english: }, ...],           # what the user said in it
#   #      study_phrases: [{ japanese:, romaji:, english: }, ...] }         # offered for the study list
#   # or nil if the AI was unavailable
class VisitFeedbackGenerator
  include VisitFeedbackPrompts # INSTRUCTIONS and SCHEMA

  # The fast model PlacePhraseGenerator uses, thinking little: the user waits on this answer on the
  # review page, and comparing their prep with a short service conversation doesn't need long reasoning
  MODEL = PlacePhraseGenerator::MODEL
  REASONING_EFFORT = :low
  AI_ERRORS = [RubyLLM::Error, Faraday::Error, JSON::ParserError].freeze
  MAX_PHRASES_USED = 20
  MAX_LINES = 80

  def self.call(visit)
    new(visit).call
  end

  def initialize(visit)
    @visit = visit
    @place = visit.place
  end

  def call
    response = RubyLLM.chat(model: MODEL).with_thinking(effort: REASONING_EFFORT)
                      .with_instructions(INSTRUCTIONS).with_schema(SCHEMA).ask(prompt)
    clean(response.parsed)
  rescue *AI_ERRORS => e
    Rails.logger.warn("[VisitFeedbackGenerator] visit #{@visit.id}: #{e.class}: #{e.message}")
    nil
  end

  private

  def prompt
    category = Place::CATEGORIES[@place.category] || @place.category
    <<~TEXT
      Place: #{@place.name} (#{category.presence || 'unknown kind of place'})
      About it: #{@place.description}

      Phrases they chose:
      #{chosen_phrases}

      Their practice with the AI staff:
      #{practice}

      The real conversation (the recording's transcript; speakers aren't marked):
      #{recording}
    TEXT
  end

  def chosen_phrases
    lines = @visit.mission_phrases.map do |phrase|
      "- #{phrase.speaker} line: #{phrase.japanese} | #{phrase.romaji} | #{phrase.english}"
    end
    lines.join("\n").presence || "(none)"
  end

  def practice
    lines = @visit.practice_log.map do |message|
      if message.wish?
        "Traveller typed in English what they wanted to say: #{message.content}"
      else
        speaker = message.role == "assistant" ? "Staff" : "Traveller"
        translation = " (#{message.translation})" if message.translation.present?
        "#{speaker}: #{message.content}#{translation}"
      end
    end
    lines.join("\n").presence || "(they didn't practise)"
  end

  def recording
    return "(they didn't record it)" unless recorded?

    @visit.transcript.presence || "(the recording has no speech in it)"
  end

  def recorded?
    @visit.recording.attached?
  end

  # The AI's output is untrusted: well-formed entries only, as plain strings, within the limits
  def clean(data)
    return unless data.is_a?(Hash)

    summary = clean_text(data["summary"], 300)
    return unless summary # no summary, no feedback

    { summary: summary, went_well: clean_texts(data["went_well"]), to_improve: clean_texts(data["to_improve"]),
      **clean_recording_parts(data),
      study_phrases: clean_list(data["study_phrases"], MAX_STUDY_PHRASES) { |phrase| clean_phrase(phrase) }
                     .uniq { |phrase| phrase[:japanese] } }
  end

  # The conversation and the phrases used come from the recording: without one there are none
  def clean_recording_parts(data)
    return { conversation: [], phrases_used: [] } unless recorded?

    { conversation: clean_list(data["conversation"], MAX_LINES) { |line| clean_line(line) },
      phrases_used: clean_list(data["phrases_used"], MAX_PHRASES_USED) { |phrase| clean_phrase(phrase) } }
  end

  def clean_text(value, max)
    value.strip.truncate(max).presence if value.is_a?(String)
  end

  def clean_texts(values)
    Array(values).filter_map { |value| clean_text(value, 300) }.first(MAX_POINTS)
  end

  def clean_list(values, max, &)
    Array(values).filter_map(&).first(max)
  end

  def clean_line(line)
    return unless line.is_a?(Hash) && SPEAKERS.include?(line["speaker"])

    japanese = clean_text(line["japanese"], 500)
    { speaker: line["speaker"], japanese: japanese, english: clean_text(line["english"], 500).to_s } if japanese
  end

  # All three texts, stripped, or nil if any is missing or too long for a phrase (200 characters)
  def clean_phrase(phrase)
    return unless phrase.is_a?(Hash)

    text = %w[japanese romaji english].to_h { |key| [key.to_sym, phrase[key].is_a?(String) ? phrase[key].strip : ""] }
    text unless text.values.any? { |value| value.empty? || value.length > 200 }
  end
end
