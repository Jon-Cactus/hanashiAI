require "test_helper"

class PhraseTranslationJobTest < ActiveJob::TestCase
  include RubyLLM::TestHelper

  setup do
    visit = users(:newcomer).start_mission!(places(:cafe))
    @phrase = visit.phrases.create!(japanese: "Two iced coffees, please", source: :prepped, speaker: :customer)
  end

  test "fills in the phrase's Japanese, romaji and English" do
    stub_replies({ japanese: "アイスコーヒーを二つください。", romaji: "Aisu kōhī o futatsu kudasai.",
                   english: "Two iced coffees, please." }.to_json)

    PhraseTranslationJob.perform_now(@phrase)

    @phrase.reload
    assert_equal "アイスコーヒーを二つください。", @phrase.japanese
    assert_equal "Aisu kōhī o futatsu kudasai.", @phrase.romaji
    assert_equal "Two iced coffees, please.", @phrase.english
  end

  test "with the AI unavailable, the phrase keeps what the chat bubble had" do
    stub_replies RubyLLM::ServerError.new("down")

    PhraseTranslationJob.perform_now(@phrase)

    assert_equal "Two iced coffees, please", @phrase.reload.japanese
  end

  test "fill_only (a phrase added to the study list) fills in only what's missing, keeping its Japanese" do
    phrase = users(:newcomer).add_to_study_list(japanese: "いらっしゃいませ。", english: "Welcome.",
                                                place: places(:cafe))
    stub_replies({ japanese: "いらっしゃいませ", romaji: "Irasshaimase", english: "Welcome!" }.to_json)

    PhraseTranslationJob.perform_now(phrase, fill_only: true)

    phrase.reload
    assert_equal ["いらっしゃいませ。", "Irasshaimase", "Welcome."], [phrase.japanese, phrase.romaji, phrase.english]
  end
end
