require "test_helper"

class UserTest < ActiveSupport::TestCase
  setup { @user = users(:traveller) }

  test "visit history groups reviewed visits by place, the latest place first" do
    konbini = visits(:konbini_ready)
    konbini.complete_review!(rating: "okay")
    travel 1.hour do
      visits(:cafe_ready).complete_review!(rating: "great")
    end

    history = @user.visit_history
    assert_equal [places(:cafe), places(:konbini)], history.keys
    # Newest first within a place: the cafe visit just reviewed, then the earlier one
    assert_equal [visits(:cafe_ready), visits(:cafe_earlier)], history[places(:cafe)]
    assert_equal [konbini], history[places(:konbini)]
  end

  test "visit history leaves out unreviewed visits and other users' visits" do
    history = @user.visit_history
    assert_equal [visits(:cafe_earlier)], history.values.flatten
  end

  test "the current mission is the latest unreviewed mission; unreviewed visits from before missions don't count" do
    # konbini_ready and cafe_ready: unreviewed, but from before the mission bar
    assert_nil @user.current_mission

    mission = @user.start_mission!(places(:cafe))
    assert mission.mission?
    assert_equal mission, @user.current_mission

    mission.completed!
    assert_equal mission, @user.current_mission # Feedback is still part of the mission

    mission.complete_review!(rating: "great")
    assert_nil @user.current_mission
  end

  test "start_mission! starts nothing while the user is already on a mission" do
    visit = @user.start_mission!(places(:cafe), [place_phrases(:cafe_order).id])
    assert visit.active?

    assert_no_difference -> { Visit.count } do
      assert_nil @user.start_mission!(places(:konbini))
    end
  end

  test "start_mission! with swap replaces a mission still getting ready elsewhere, and nothing later on" do
    old = @user.start_mission!(places(:cafe))

    assert_nil @user.start_mission!(places(:cafe), [], swap: true) # same place: nothing to swap
    swapped = @user.start_mission!(places(:konbini), [], swap: true)
    assert_equal places(:konbini), swapped.place
    assert_not Visit.exists?(old.id)

    swapped.ready! # out at the konbini: too late to swap
    assert_nil @user.start_mission!(places(:cafe), [], swap: true)
    assert_equal swapped, @user.current_mission
  end

  # --- The study list: every add goes through add_to_study_list ---

  test "add_to_study_list saves a phrase from a visit on that visit and its place" do
    visit = visits(:konbini_ready)
    phrase = @user.add_to_study_list(japanese: " 温めますか？ ", romaji: "Atatamemasu ka?", english: "Heat it?",
                                     speaker: :staff, place: places(:cafe), visit: visit)
    assert phrase.persisted?
    assert phrase.saved?
    assert_equal "温めますか？", phrase.japanese
    assert_equal [visit, places(:konbini)], [phrase.visit, phrase.place] # the visit's place wins
    assert_includes @user.study_phrases, phrase
  end

  test "add_to_study_list without a visit keeps just the place" do
    phrase = @user.add_to_study_list(japanese: "いらっしゃいませ", english: "Welcome", place: places(:cafe))
    assert_nil phrase.visit
    assert_includes @user.study_phrases_at(places(:cafe)), phrase
  end

  test "a phrase already on the study list, from any visit or place, isn't added twice" do
    on_list = phrases(:heard_phrase) # on the cafe visit
    phrase = nil
    assert_no_difference("Phrase.count") do
      phrase = @user.add_to_study_list(japanese: on_list.japanese, place: places(:konbini))
    end
    assert_equal on_list, phrase
    assert_not phrase.previously_new_record?
  end

  test "a mission's copy of a phrase isn't on the study list, so the phrase can still be added" do
    assert phrases(:cafe_hot).prepped?
    assert_difference("@user.study_phrases.count", 1) do
      @user.add_to_study_list(japanese: phrases(:cafe_hot).japanese, place: places(:cafe))
    end
  end

  test "another user's study list doesn't count" do
    users(:other_traveller).add_to_study_list(japanese: "温めますか？", place: places(:konbini))
    assert_difference("@user.study_phrases.count", 1) do
      @user.add_to_study_list(japanese: "温めますか？", place: places(:konbini))
    end
  end
end
