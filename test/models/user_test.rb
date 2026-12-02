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
end
