require "test_helper"

class VisitTest < ActiveSupport::TestCase
  setup { @konbini_visit = visits(:konbini_ready) }

  test "complete_review! saves the rating, the phrases used and puts the visit in the history" do
    used = phrases(:konbini_phrase_0)
    freeze_time do
      assert @konbini_visit.complete_review!(rating: "great", used_phrase_ids: [used.id])

      @konbini_visit.reload
      assert @konbini_visit.great?
      assert @konbini_visit.completed?
      assert_equal Time.current, @konbini_visit.reviewed_at
      assert_equal "😆", @konbini_visit.rating_emoji
    end
    assert_equal [used.japanese], @konbini_visit.used_phrases.pluck(:japanese)
  end

  test "a visit can only be reviewed once" do
    @konbini_visit.complete_review!(rating: "great")
    assert_equal false, @konbini_visit.complete_review!(rating: "rough")
    assert @konbini_visit.reload.great?
  end

  test "a review needs a valid rating, and saves nothing without one" do
    [nil, "", "amazing"].each do |rating|
      assert_raises(ActiveRecord::RecordInvalid) do
        @konbini_visit.complete_review!(rating: rating, used_phrase_ids: [phrases(:konbini_phrase_0).id])
      end
    end
    assert_not @konbini_visit.reload.reviewed?
    assert_empty @konbini_visit.used_phrases
  end

  test "deleting a visit deletes its phrases, used phrases and messages" do
    @konbini_visit.complete_review!(rating: "okay", used_phrase_ids: [phrases(:konbini_phrase_0).id])
    @konbini_visit.messages.create!(purpose: :review, role: "user", content: "Hi")

    assert_difference -> { Phrase.count } => -7, -> { UsedPhrase.count } => -1, -> { Message.count } => -1 do
      @konbini_visit.destroy!
    end
  end

  test "deleting a user with visits and phrases works" do
    assert_difference("Visit.count", -3) { users(:traveller).destroy! }
  end

  test "phrases from another visit can't be marked used" do
    @konbini_visit.complete_review!(rating: "okay", used_phrase_ids: [phrases(:cafe_hot).id])
    assert_empty @konbini_visit.used_phrases
  end
end

class VisitReviewPhrasesTest < ActiveSupport::TestCase
  setup { @visit = visits(:cafe_ready) }

  test "the review list has this visit's phrases, earlier ones here and the place's key phrases, once each" do
    choices = @visit.review_phrase_choices

    assert_equal [phrases(:cafe_hot), phrases(:heard_phrase), phrases(:manual_phrase)], choices.first(3)
    assert_includes choices, phrases(:earlier_cafe_phrase)
    assert_includes choices, place_phrases(:cafe_greeting)
    assert_not_includes choices, phrases(:konbini_hot) # another place
    # ラテをください is both an earlier phrase and a key phrase: listed once
    assert_equal 1, choices.count { |phrase| phrase.japanese == "ラテをください" }
  end

  test "ticked key phrases and earlier phrases are recorded as used, without new phrases" do
    assert_no_difference("Phrase.count") do
      @visit.complete_review!(rating: "great",
                              used_phrase_ids: [phrases(:earlier_cafe_phrase).id],
                              used_place_phrase_ids: [place_phrases(:cafe_greeting).id])
    end

    used = @visit.used_phrases.order(:id)
    assert_equal %w[レシートをください いらっしゃいませ], used.pluck(:japanese) # in the list's order
    assert used.all?(&:staff?)
  end

  test "used phrases survive the place's starter phrases being regenerated" do
    @visit.complete_review!(rating: "okay", used_place_phrase_ids: [place_phrases(:cafe_greeting).id])
    @visit.place.place_phrases.delete_all
    assert_equal ["Welcome"], @visit.used_phrases.reload.pluck(:english)
  end

  test "other users' phrases and other places' key phrases are ignored" do
    other = visits(:other_users_visit).phrases.create!(japanese: "他人", romaji: "Tanin", english: "Someone else's")
    konbini_line = places(:konbini).place_phrases.create!(position: 1, stage: :ordering, japanese: "これ",
                                                          romaji: "Kore", english: "This")

    @visit.complete_review!(rating: "great", used_phrase_ids: [other.id], used_place_phrase_ids: [konbini_line.id])
    assert_empty @visit.used_phrases
  end

  test "keep_place_phrases copies only the place's own starter phrases onto the visit" do
    visit = users(:newcomer).visits.create!(place: places(:cafe))
    other_place = places(:konbini).place_phrases.create!(position: 1, stage: :ordering, speaker: :customer,
                                                         japanese: "これください", romaji: "Kore kudasai",
                                                         english: "This, please")

    visit.keep_place_phrases([place_phrases(:cafe_greeting).id, other_place.id])

    assert_equal ["いらっしゃいませ"], visit.mission_phrases.map(&:japanese)
    kept = visit.mission_phrases.first
    assert kept.prepped?
    assert kept.staff?
  end

  test "with no phrases chosen, a place with fewer starter phrases than the count keeps them all" do
    visit = users(:newcomer).visits.create!(place: places(:cafe))
    visit.keep_place_phrases([])
    assert_equal %w[ラテをください いらっしゃいませ], visit.mission_phrases.map(&:japanese)
  end

  test "changing the mission's phrases keeps exactly the place's own ticked phrases, even none" do
    visit = users(:newcomer).start_mission!(places(:cafe))
    visit.update!(mission_title: "Order a latte")
    konbini_line = places(:konbini).place_phrases.create!(position: 1, stage: :ordering, speaker: :customer,
                                                          japanese: "これください", romaji: "Kore kudasai",
                                                          english: "This, please")

    assert visit.change_mission_phrases!([place_phrases(:cafe_greeting).id, konbini_line.id])
    assert_equal ["いらっしゃいませ"], visit.mission_phrases.map(&:japanese)
    assert_nil visit.reload.mission_title

    visit.change_mission_phrases!([])
    assert_empty visit.mission_phrases # no default picks once the mission has started
  end

  test "a mission's phrases can't change once it's out listening" do
    visit = users(:newcomer).start_mission!(places(:cafe))
    visit.ready!

    assert_not visit.change_mission_phrases!([])
    assert_equal 2, visit.mission_phrases.count
  end

  test "phrases_still_needed: how many more the mission needs to start listening" do
    visit = users(:newcomer).start_mission!(places(:cafe)) # the cafe's 2 starter phrases
    assert_equal 1, visit.phrases_still_needed

    visit.change_mission_phrases!([])
    assert_equal Visit::MISSION_PHRASE_COUNT, visit.phrases_still_needed

    # Visits from before the mission bar have no chosen phrases and aren't held back
    assert_equal 0, users(:newcomer).visits.create!(place: places(:cafe)).phrases_still_needed
  end

  test "the mission's step follows the visit's status" do
    visit = visits(:konbini_ready)
    assert_equal "Listen", visit.mission_step
    visit.active!
    assert_equal "Get ready", visit.mission_step
    visit.completed!
    assert_equal "Feedback", visit.mission_step
  end
end
