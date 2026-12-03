# Called by the AI in PhraseFinderChat once it's confident which phrase the
# traveller heard. Puts it on the traveller's study list as a "heard" phrase on the
# visit, the same way the study button does (User#add_to_study_list).
class RecordPhraseTool < RubyLLM::Tool
  description "Saves a Japanese phrase the traveller heard to their study list. " \
              "Only call this once you are confident which phrase they heard. Call it once per phrase."
  parameter :japanese, description: "The phrase in natural Japanese, as staff would say it"
  parameter :romaji, description: "The phrase in Hepburn romaji"
  parameter :english, description: "A short, plain English meaning"

  # Phrases saved during this chat turn, so the page can show them
  attr_reader :recorded

  def initialize(visit)
    super()
    @visit = visit
    @recorded = []
  end

  # The return value is what the AI sees as the tool's result
  # Already on the list: matched on the exact Japanese, from any visit (no case-folding of AI text, see
  # CLAUDE.md, Ruby 3.3.5 constraint)
  def execute(japanese:, romaji:, english:)
    phrase = @visit.user.add_to_study_list(japanese: japanese, romaji: romaji, english: english, speaker: :staff,
                                           place: @visit.place, visit: @visit, source: :heard)
    return "Could not save: #{phrase.errors.full_messages.to_sentence}" unless phrase.persisted?
    return "Already on the traveller's study list." unless phrase.previously_new_record?

    @recorded << phrase
    "Saved to the traveller's study list."
  end
end
