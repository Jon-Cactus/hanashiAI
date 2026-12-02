require "test_helper"

class VisitFeedbackGeneratorTest < ActiveSupport::TestCase
  include RubyLLM::TestHelper

  setup do
    @visit = users(:newcomer).start_mission!(places(:cafe), [place_phrases(:cafe_order).id])
    @visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ", translation: "Welcome")
    @visit.messages.wish.create!(role: "user", content: "I want it iced")
    @visit.messages.prep.create!(role: "user", content: "アイスでお願いします", translation: "Iced, please")
    @visit.messages.review.create!(role: "user", content: "What did they say about a bag?")
  end

  def answer(**changes)
    { summary: "Nice work.", went_well: ["You smiled"], to_improve: ["Speak up"],
      conversation: [{ speaker: "staff", japanese: "いらっしゃいませ", english: "Welcome" }],
      phrases_used: [{ japanese: "ラテをください", romaji: "Rate o kudasai", english: "A latte, please" }],
      study_phrases: [{ japanese: "温めますか？", romaji: "Atatamemasu ka?", english: "Shall I heat it?" }] }
      .merge(changes).to_json
  end

  def record(transcript)
    @visit.update!(recording: recording_upload, transcript: transcript)
  end

  test "the AI hears everything the user did: chosen phrases, the practice and what they typed, the recording" do
    record("いらっしゃいませ。ラテをください。")
    prompt = VisitFeedbackGenerator.new(@visit).send(:prompt)

    assert_includes prompt, "Place: Test Cafe"
    assert_includes prompt, "- customer line: ラテをください | Rate o kudasai | A latte, please"
    assert_includes prompt, "Staff: いらっしゃいませ (Welcome)\n" \
                            "Traveller typed in English what they wanted to say: I want it iced\n" \
                            "Traveller: アイスでお願いします (Iced, please)"
    assert_includes prompt, "いらっしゃいませ。ラテをください。"
    assert_not_includes prompt, "What did they say about a bag?" # the review chat isn't part of it
  end

  test "without a recording the AI is told so, and the conversation and phrases used stay empty" do
    stub_replies answer
    prompt = VisitFeedbackGenerator.new(@visit).send(:prompt)
    feedback = VisitFeedbackGenerator.call(@visit)

    assert_includes prompt, "(they didn't record it)"
    assert_equal "Nice work.", feedback[:summary]
    assert_empty feedback[:conversation]
    assert_empty feedback[:phrases_used]
    assert_equal ["温めますか？"], feedback[:study_phrases].pluck(:japanese)
  end

  test "a recording with no speech in it says so" do
    record("")
    assert_includes VisitFeedbackGenerator.new(@visit).send(:prompt), "(the recording has no speech in it)"
  end

  test "the AI's answer is cleaned: malformed entries dropped, lists capped, study phrases once each" do
    record("…")
    stub_replies answer(
      went_well: ["  One  ", "", 7, "Two", "Three", "Four"],
      conversation: [{ speaker: "staff", japanese: " はい ", english: "Yes" },
                     { speaker: "manager", japanese: "どうも", english: "Thanks" },
                     { speaker: "traveller", japanese: "", english: "(silence)" }],
      phrases_used: [{ japanese: "ラテ", romaji: "", english: "Latte" },
                     { japanese: "あ" * 201, romaji: "a", english: "a" },
                     { japanese: "ラテをください", romaji: "Rate o kudasai", english: "A latte, please" }],
      study_phrases: [{ japanese: "温めますか？", romaji: "Atatamemasu ka?", english: "Shall I heat it?" },
                      { japanese: "温めますか？", romaji: "Atatamemasu ka", english: "Heat it?" }]
    )

    feedback = VisitFeedbackGenerator.call(@visit)

    assert_equal %w[One Two], feedback[:went_well] # only the critical points
    assert_equal [{ speaker: "staff", japanese: "はい", english: "Yes" }], feedback[:conversation]
    assert_equal ["ラテをください"], feedback[:phrases_used].pluck(:japanese)
    assert_equal ["Shall I heat it?"], feedback[:study_phrases].pluck(:english)
  end

  test "asks the fast model, thinking little, so the review page doesn't wait long" do
    stub_replies answer
    chats = []
    original = RubyLLM.method(:chat)
    RubyLLM.define_singleton_method(:chat) { |**options| original.call(**options).tap { |chat| chats << chat } }

    VisitFeedbackGenerator.call(@visit)

    assert_equal "gpt-6.1-terra", chats.sole.model.id
    assert_equal({ effort: :low }, chats.sole.thinking)
  ensure
    RubyLLM.define_singleton_method(:chat, original)
  end

  test "no feedback without a summary, or with the AI unavailable" do
    stub_replies answer(summary: nil)
    assert_nil VisitFeedbackGenerator.call(@visit)

    stub_replies RubyLLM::ServerError.new("down")
    assert_nil VisitFeedbackGenerator.call(@visit)
  end
end
