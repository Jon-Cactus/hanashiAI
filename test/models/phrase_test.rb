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

  test "the study list is every phrase the user added (not a mission's copies), due straight away" do
    expected = [phrases(:earlier_cafe_phrase), phrases(:heard_phrase), phrases(:manual_phrase)].map(&:id).sort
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

  test "new cards: ✗ in 10 minutes, ✓ in 1 day" do
    assert_equal 0, @phrase.schedule_for("forgot").first
    assert_equal 1, @phrase.schedule_for("knew").first
  end

  test "✓ grows the interval by the ease, always by at least a day" do
    @phrase.interval_days = 10
    assert_equal 25, @phrase.schedule_for("knew").first # 10 x 2.5

    @phrase.assign_attributes(interval_days: 1, ease: 1.3)
    assert_equal 2, @phrase.schedule_for("knew").first
  end

  test "ease drops on ✗ and rises on ✓, between 1.3 and 3.0" do
    assert_in_delta 2.3, @phrase.schedule_for("forgot").last
    assert_in_delta 2.6, @phrase.schedule_for("knew").last

    @phrase.ease = 1.35
    assert_in_delta 1.3, @phrase.schedule_for("forgot").last
    @phrase.ease = 2.95
    assert_in_delta 3.0, @phrase.schedule_for("knew").last
  end

  test "study! saves the schedule and counts each answer" do
    freeze_time do
      @phrase.study!("knew")
      assert_equal 1, @phrase.reload.interval_days
      assert_equal 1.day.from_now, @phrase.due_at

      @phrase.study!("knew")
      assert_equal 3, @phrase.reload.interval_days # 1 x 2.6, rounded

      @phrase.study!("forgot")
      assert_equal 0, @phrase.reload.interval_days
      assert_equal 10.minutes.from_now, @phrase.due_at
      assert_not_includes @user.study_phrases.due, @phrase
      assert_equal [2, 1], [@phrase.knew_count, @phrase.forgot_count]
    end
  end

  test "a card missed often comes round more often than one always known" do
    missed = @phrase.dup.tap(&:save!)
    known = @phrase.dup.tap(&:save!)
    3.times { missed.study!("forgot") }
    3.times { known.study!("knew") }
    missed.study!("knew")
    known.study!("knew")
    assert_operator missed.reload.interval_days, :<, known.reload.interval_days
  end

  test "extra practice order: just missed, then lowest ease, then soonest due" do
    hard = @phrase.dup.tap { |p| p.update!(ease: 1.5, interval_days: 3, due_at: 3.days.from_now) }
    easy = @phrase.dup.tap { |p| p.update!(ease: 2.8, interval_days: 1, due_at: 1.day.from_now) }
    missed = @phrase.dup.tap { |p| p.update!(ease: 2.8, interval_days: 0, due_at: 10.minutes.from_now) }
    ordered = Phrase.where(id: [hard, easy, missed]).extra_practice_order
    assert_equal [missed, hard, easy], ordered.to_a
  end

  test "an unknown grade raises" do
    assert_raises(ArgumentError) { @phrase.study!("perfect") }
  end
end
