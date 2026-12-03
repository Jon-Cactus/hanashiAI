require "test_helper"

class PracticePhrasesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include RubyLLM::TestHelper

  setup do
    @user = users(:newcomer)
    @visit = @user.start_mission!(places(:cafe))
    @message = @visit.messages.create!(role: "assistant", content: "いらっしゃいませ。", translation: "Welcome.",
                                       purpose: :prep)
    sign_in @user
    # A fake AI answer for PhraseTranslationJob (it runs right away now), so the tests never call OpenAI
    stub_replies({ japanese: "いらっしゃいませ。", romaji: "Irasshaimase.", english: "Welcome." }.to_json)
  end

  test "+ adds the bubble's line to the mission's phrases, with its romaji filled in right away" do
    post visit_practice_phrases_path(@visit), params: { message_id: @message.id }, as: :turbo_stream

    phrase = @visit.mission_phrases.find_by(japanese: "いらっしゃいませ。")
    assert_equal "Irasshaimase.", phrase.romaji
    assert_equal "Welcome.", phrase.english
    assert phrase.staff?
    assert_includes response.body, "fa-check"
  end

  test "tapping + twice adds the line only once" do
    2.times { post visit_practice_phrases_path(@visit), params: { message_id: @message.id }, as: :turbo_stream }

    assert_equal 1, @visit.mission_phrases.where(japanese: "いらっしゃいませ。").count
  end

  test "an off-topic line can't be added" do
    @message.update!(off_topic: true)

    post visit_practice_phrases_path(@visit), params: { message_id: @message.id }, as: :turbo_stream

    assert_not @visit.mission_phrases.exists?(japanese: "いらっしゃいませ。")
  end

  test "someone else's visit is a 404" do
    sign_in users(:other_traveller)

    post visit_practice_phrases_path(@visit), params: { message_id: @message.id }, as: :turbo_stream

    assert_response :not_found
  end
end
