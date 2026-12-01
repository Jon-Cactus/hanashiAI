require "test_helper"

class PhraseTest < ActiveSupport::TestCase
  setup do
    @user = users(:traveller)
    @phrase = phrases(:heard_phrase)
  end

  test "a phrase needs at least one of japanese, romaji or english" do
    phrase = visits(:cafe_ready).phrases.new(source: :manual)
    assert_not phrase.valid?
    phrase.romaji = "Pointo kaado"
    assert phrase.valid?
  end

  test "phrase fields are limited to 200 characters" do
    phrase = visits(:cafe_ready).phrases.new(source: :manual, english: "a" * 201)
    assert_not phrase.valid?
  end

  test "the study list is the user's heard phrases, due straight away" do
    expected = [phrases(:earlier_cafe_phrase), phrases(:heard_phrase)].map(&:id).sort
    assert_equal expected, @user.study_phrases.ids.sort
    assert_equal expected, @user.study_phrases.due.ids.sort
    assert_empty users(:other_traveller).study_phrases
  end

  test "the same Japanese heard on two visits is one card, the first one added" do
    duplicate = visits(:konbini_ready).phrases.create!(source: :heard, japanese: @phrase.japanese,
                                                       english: "Bag?", created_at: 1.minute.from_now)
    assert_includes @user.study_phrases, @phrase
    assert_not_includes @user.study_phrases, duplicate
  end

  test "heard phrases without Japanese are separate cards" do
    a = visits(:cafe_ready).phrases.create!(source: :heard, romaji: "Nanika")
    b = visits(:cafe_ready).phrases.create!(source: :heard, romaji: "Betsu")
    assert_includes @user.study_phrases, a
    assert_includes @user.study_phrases, b
  end

  test "new cards: again in 10 minutes, hard and good in 1 day, easy in 4" do
    assert_equal 0, @phrase.schedule_for("again").first
    assert_equal 1, @phrase.schedule_for("hard").first
    assert_equal 1, @phrase.schedule_for("good").first
    assert_equal 4, @phrase.schedule_for("easy").first
  end

  test "intervals grow with ease, and always by at least a day on a pass" do
    @phrase.interval_days = 10
    assert_equal 12, @phrase.schedule_for("hard").first
    assert_equal 25, @phrase.schedule_for("good").first  # 10 x 2.5
    assert_equal 33, @phrase.schedule_for("easy").first  # 10 x 2.5 x 1.3

    @phrase.assign_attributes(interval_days: 1, ease: 1.3)
    assert_equal 2, @phrase.schedule_for("hard").first
  end

  test "ease drops on again and hard, rises on easy, and never goes below 1.3" do
    assert_in_delta 2.3, @phrase.schedule_for("again").last
    assert_in_delta 2.35, @phrase.schedule_for("hard").last
    assert_in_delta 2.5, @phrase.schedule_for("good").last
    assert_in_delta 2.65, @phrase.schedule_for("easy").last

    @phrase.ease = 1.35
    assert_in_delta 1.3, @phrase.schedule_for("again").last
  end

  test "study! saves the schedule" do
    freeze_time do
      @phrase.study!("good")
      assert_equal 1, @phrase.reload.interval_days
      assert_equal 1.day.from_now, @phrase.due_at

      @phrase.study!("again")
      assert_equal 0, @phrase.reload.interval_days
      assert_equal 10.minutes.from_now, @phrase.due_at
      assert_not_includes @user.study_phrases.due, @phrase
    end
  end

  test "an unknown grade raises" do
    assert_raises(ArgumentError) { @phrase.study!("perfect") }
  end
end
