require "test_helper"

class PhraseFinderChatTest < ActiveSupport::TestCase
  include RubyLLM::TestHelper

  setup do
    @visit = visits(:konbini_ready)
    @chat = PhraseFinderChat.new(@visit)
  end

  # Saves the user's message (as the controller does) and asks for a reply
  def reply_to(text)
    @chat.reply_to(@visit.messages.review.create!(role: "user", content: text))
  end

  test "a clarifying question is saved as a review message" do
    stub_replies "Was the staff member holding anything when they said it?"

    result = reply_to("The cashier said something like 'pointo kaado'")

    assert_equal ["user", "assistant"], @visit.messages.review.order(:id).pluck(:role)
    assert_equal "Was the staff member holding anything when they said it?", result.reply.content
    assert_empty result.phrases
  end

  test "when the AI is confident it records the phrase on the user's study list" do
    stub_replies tool_call(:record_phrase, japanese: "ポイントカードはお持ちですか？",
                                           romaji: "Pointo kaado wa omochi desu ka?",
                                           english: "Do you have a point card?"),
                 "That was 'Do you have a point card?'. I've added it to your study list."

    result = nil
    assert_difference "@visit.phrases.heard.count", 1 do
      result = reply_to("They held up a card and said 'pointo kaado wa'")
    end

    phrase = result.phrases.sole
    assert_equal "ポイントカードはお持ちですか？", phrase.japanese
    assert_includes @visit.user.study_phrases, phrase
    assert phrase.staff?
    assert_equal @visit.place, phrase.visit.place
  end

  test "recording the same phrase twice on a visit doesn't duplicate it" do
    @visit.phrases.create!(source: :heard, japanese: "温めますか？", english: "Shall I heat it up?")
    stub_replies tool_call(:record_phrase, japanese: "温めますか？", romaji: "Atatamemasu ka?",
                                           english: "Shall I heat it up?"),
                 "It's already on your list."

    assert_no_difference "Phrase.count" do
      reply_to("Something about atatame")
    end
  end

  test "a phrase already on the study list from another visit isn't recorded again" do
    on_list = phrases(:heard_phrase) # from the cafe
    stub_replies tool_call(:record_phrase, japanese: on_list.japanese, romaji: on_list.romaji,
                                           english: on_list.english),
                 "That's already on your list."

    result = nil
    assert_no_difference("Phrase.count") { result = reply_to("Something about fukuro") }
    assert_empty result.phrases
  end

  test "the AI only sees this visit's review chat, not the prep chat" do
    @visit.messages.create!(purpose: :prep, role: "user", content: "Prep question")
    @visit.messages.create!(purpose: :review, role: "user", content: "Earlier review question")
    @visit.messages.create!(purpose: :review, role: "assistant", content: "Earlier review answer")
    stub_replies "OK"

    sent = reply_to("New question").chat.messages.select { |m| %i[user assistant].include?(m.role) }

    assert_equal ["Earlier review question", "Earlier review answer", "New question", "OK"], sent.map(&:content)
  end

  test "an API failure keeps the user's message and returns an apology" do
    stub_replies RubyLLM::ServerError.new("OpenAI is down")

    result = reply_to("Hello?")

    assert result.error?
    assert_equal ["user"], @visit.messages.review.pluck(:role)
  end
end
