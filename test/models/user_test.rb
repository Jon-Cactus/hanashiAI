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
end
