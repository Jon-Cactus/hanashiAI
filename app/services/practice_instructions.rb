# The practice chat's instructions (PracticeMessageJob's system message), built again on every turn so a
# change of phrases, or the mission's line once MissionTitleJob has written it, reaches the AI's next line: the shop,
# why the traveller is visiting (the mission's goal and the phrases they chose), then the place's other
# starter phrases as backup. With no chosen phrases the place's phrases lead, as before missions.
#
#   PracticeInstructions.for(visit) # => "You are a friendly staff member…"
class PracticeInstructions
  include PracticePrompts

  def self.for(visit)
    new(visit).to_s
  end

  def initialize(visit)
    @visit = visit
    @place = visit.place
    @chosen = visit.mission_phrases.to_a
  end

  def to_s
    [SYSTEM_PROMPT.chomp, shop, goal, mission, place_phrases].compact_blank.join("\n\n")
  end

  private

  def shop
    category = Place::CATEGORIES[@place.category] || @place.category
    "The shop: #{@place.name} (#{category}). #{@place.description}"
  end

  # The mission's line ("Order a hot coffee to go"), once MissionTitleJob has written it
  def goal
    "The traveller's goal for this visit: #{@visit.mission_title}" if @visit.mission_title.present?
  end

  def mission
    return if @chosen.empty?

    lines = @chosen.map { |phrase| "- #{phrase.speaker}: #{phrase.japanese} | #{phrase.romaji} | #{phrase.english}" }
    "#{MISSION_RULES}#{lines.join("\n")}"
  end

  # The main material without chosen phrases; otherwise backup, without the chosen ones (kept phrases are
  # copies, matched on their exact Japanese text)
  def place_phrases
    chosen_japanese = @chosen.map(&:japanese)
    others = @place.place_phrases.reject { |phrase| chosen_japanese.include?(phrase.japanese) }
    return if others.empty?

    lines = others.map do |phrase|
      "- #{phrase.speaker} (#{phrase.stage}): #{phrase.japanese} | #{phrase.romaji} | #{phrase.english}"
    end
    "#{@chosen.empty? ? PLACE_PHRASES_RULES : BACKUP_PHRASES_RULES}#{lines.join("\n")}"
  end
end
