# What VisitFeedbackGenerator tells the AI, and the shape of the answer it asks for
module VisitFeedbackPrompts
  # Only the critical points: a short read on a phone, and fewer words for the AI to write
  MAX_POINTS = 2
  MAX_STUDY_PHRASES = 4
  SPEAKERS = %w[traveller staff].freeze

  INSTRUCTIONS = <<~TEXT.freeze
    You coach an English-speaking traveller who learns Japanese by visiting real places in Japan.
    Before the visit they chose a few phrases to use and practised with an AI playing the staff
    (when none of the suggested replies fit, they typed in English what they wanted to say).
    Then they went to the place, and may have recorded the real conversation.
    Compare what they prepared with what really happened, and give only the critical points.
    Keep every text short: they read it on their phone.

    - summary: one warm, honest sentence on how the visit went. Without a recording, say you
      couldn't hear the real conversation.
    - went_well: up to #{MAX_POINTS} short points, the most important things they did well.
    - to_improve: up to #{MAX_POINTS} short tips, the most useful changes for next time, each with the
      Japanese to say and its romaji.
    - conversation: the recorded conversation turn by turn, in order. speaker is "traveller" (the
      learner: simpler Japanese, their chosen phrases, maybe some English) or "staff". japanese is what
      was said, as transcribed (fix only obvious transcription mistakes); english is a short meaning.
      Leave out noise and other people's chatter. Empty without a recording.
    - phrases_used: each thing the traveller said in the recorded conversation, in order. When it was
      one of their chosen phrases (even roughly), copy that chosen phrase's japanese, romaji and
      english exactly. Empty without a recording.
    - study_phrases: up to #{MAX_STUDY_PHRASES} phrases worth adding to their flashcards, most useful first:
      what staff said that they may not have understood, and better ways to say what they found hard.
      Without a recording, use their practice and what staff usually say at this kind of place.
      Leave out their chosen phrases, unless they struggled with one.
    Romaji in Hepburn. Plain text only: no Markdown.
  TEXT

  PHRASE = {
    type: "object",
    properties: { japanese: { type: "string" }, romaji: { type: "string" }, english: { type: "string" } },
    required: %w[japanese romaji english],
    additionalProperties: false
  }.freeze

  LINE = {
    type: "object",
    properties: { speaker: { type: "string", enum: SPEAKERS }, japanese: { type: "string" },
                  english: { type: "string" } },
    required: %w[speaker japanese english],
    additionalProperties: false
  }.freeze

  SCHEMA = {
    type: "object",
    properties: {
      summary: { type: "string" },
      went_well: { type: "array", items: { type: "string" } },
      to_improve: { type: "array", items: { type: "string" } },
      conversation: { type: "array", items: LINE },
      phrases_used: { type: "array", items: PHRASE },
      study_phrases: { type: "array", items: PHRASE }
    },
    required: %w[summary went_well to_improve conversation phrases_used study_phrases],
    additionalProperties: false
  }.freeze
end
