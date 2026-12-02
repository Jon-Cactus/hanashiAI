# Asks the AI for the mission line shown in the mission bar ("Order a hot coffee to go"), based on
# the place and the phrases the user chose to keep for the visit. Run in the background by MissionTitleJob.
#
#   MissionTitleGenerator.call(visit) # => "Order a hot coffee to go", or nil if the AI is unavailable
class MissionTitleGenerator
  MAX_LENGTH = 60
  # The fast model PlacePhraseGenerator uses: one short line doesn't need the default model
  MODEL = PlacePhraseGenerator::MODEL
  AI_ERRORS = [RubyLLM::Error, Faraday::Error, JSON::ParserError].freeze

  INSTRUCTIONS = <<~TEXT.freeze
    You set a small real-world mission for an English-speaking traveller practising Japanese
    at a place in Japan. Given the place and the phrases they chose to use there, write one
    short mission in English saying what they will do: an instruction of 3 to 7 words, such as
    "Order a hot coffee to go" or "Buy a snack and pay by card". Base it on the chosen phrases.
    No Japanese, no quotation marks, no full stop.
  TEXT

  SCHEMA = {
    type: "object",
    properties: { mission: { type: "string" } },
    required: ["mission"],
    additionalProperties: false
  }.freeze

  def self.call(visit)
    new(visit).call
  end

  def initialize(visit)
    @visit = visit
    @place = visit.place
  end

  def call
    response = RubyLLM.chat(model: MODEL).with_instructions(INSTRUCTIONS).with_schema(SCHEMA).ask(prompt)
    clean(response.parsed)
  rescue *AI_ERRORS => e
    Rails.logger.warn("[MissionTitleGenerator] visit #{@visit.id}: #{e.class}: #{e.message}")
    nil
  end

  private

  def prompt
    category = Place::CATEGORIES[@place.category] || @place.category
    lines = @visit.mission_phrases.map { |phrase| "- #{phrase.speaker}: #{phrase.japanese} (#{phrase.english})" }
    "Place: #{@place.name}\nKind of place: #{category.presence || 'unknown'}\nAbout it: #{@place.description}\n" \
      "Chosen phrases:\n#{lines.join("\n").presence || '(none)'}"
  end

  # The AI's output is untrusted: a plain, short, single line, or nil (the bar keeps its default line)
  def clean(data)
    mission = data["mission"] if data.is_a?(Hash)
    return unless mission.is_a?(String)

    mission = mission.strip.delete_prefix('"').delete_suffix('"').delete_suffix(".").strip
    mission unless mission.empty? || mission.length > MAX_LENGTH || mission.include?("\n")
  end
end
