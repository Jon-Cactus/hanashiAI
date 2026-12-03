require "test_helper"

class VisitTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { @konbini_visit = visits(:konbini_ready) }

  test "complete_review! saves the rating and puts the visit in the history" do
    freeze_time do
      assert @konbini_visit.complete_review!(rating: "great")

      @konbini_visit.reload
      assert @konbini_visit.great?
      assert @konbini_visit.completed?
      assert_equal Time.current, @konbini_visit.reviewed_at
      assert_equal "😆", @konbini_visit.rating_emoji
    end
  end

  test "a visit can only be reviewed once" do
    @konbini_visit.complete_review!(rating: "great")
    assert_equal false, @konbini_visit.complete_review!(rating: "rough")
    assert @konbini_visit.reload.great?
  end

  test "a review needs a valid rating, and saves nothing without one" do
    [nil, "", "amazing"].each do |rating|
      assert_raises(ActiveRecord::RecordInvalid) { @konbini_visit.complete_review!(rating: rating) }
      assert_not @konbini_visit.reviewed? # not even in memory: the form is shown again
    end
    assert_not @konbini_visit.reload.reviewed?
  end

  test "deleting a visit deletes its phrases, used phrases, messages and recording" do
    @konbini_visit.update!(recording: recording_upload)
    @konbini_visit.used_phrases.create!(japanese: "フレーズ0")
    @konbini_visit.messages.create!(purpose: :review, role: "user", content: "Hi")

    assert_difference -> { Phrase.count } => -7, -> { UsedPhrase.count } => -1, -> { Message.count } => -1 do
      assert_enqueued_with(job: ActiveStorage::PurgeJob) { @konbini_visit.destroy! }
    end
  end

  test "deleting a visit (Swap place) keeps the phrases added to the study list on it, at their place" do
    saved = @konbini_visit.user.add_to_study_list(japanese: "温めますか？", english: "Heat it?",
                                                  place: @konbini_visit.place, visit: @konbini_visit)
    @konbini_visit.destroy!
    saved.reload
    assert_nil saved.visit
    assert_equal places(:konbini), saved.place
    assert_includes users(:traveller).study_phrases, saved
  end

  test "deleting a user with visits and phrases works" do
    users(:traveller).add_to_study_list(japanese: "温めますか？", place: places(:konbini)) # no visit
    assert_difference("Visit.count", -3) { users(:traveller).destroy! }
    assert_not Phrase.exists?(user_id: users(:traveller).id)
  end
end

# The listening page's recording and the AI's feedback (the VisitFeedback concern)
class VisitFeedbackTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { @visit = visits(:konbini_ready) }

  test "finishing listening with a recording keeps it, completes the visit and asks for feedback" do
    assert_enqueued_with(job: VisitFeedbackJob, args: [@visit]) do
      assert @visit.finish_listening!(audio: recording_upload)
    end

    @visit.reload
    assert @visit.completed?
    assert @visit.feedback_pending?
    assert @visit.recording.attached?
  end

  test "finishing listening without a recording asks for feedback too" do
    assert_enqueued_jobs(1, only: VisitFeedbackJob) { assert @visit.finish_listening! }
    assert_not @visit.reload.recording.attached?
  end

  test "only a visit out listening can finish listening" do
    @visit.finish_listening!
    assert_no_enqueued_jobs do
      assert_not @visit.finish_listening!(audio: recording_upload)
      @visit.active!
      assert_not @visit.finish_listening!
    end
    assert_not @visit.reload.recording.attached?
  end

  test "feedback is asked for again only once the visit is over, and only when it failed or never was" do
    assert_not @visit.request_feedback! # still out listening

    @visit.update!(status: :completed, feedback_status: nil)
    assert @visit.request_feedback!
    assert @visit.feedback_pending?
    assert_not @visit.request_feedback! # already on its way

    @visit.feedback_failed!
    assert @visit.request_feedback!
  end

  test "one job at a time: the first claims pending feedback, the next finds it taken" do
    @visit.update!(status: :completed, feedback_status: :pending)
    assert @visit.start_feedback!
    assert @visit.reload.feedback_processing?
    assert_not @visit.start_feedback!
  end

  test "saved feedback replaces the phrases used, rather than adding to them" do
    feedback = { summary: "Nice", went_well: [], to_improve: [], conversation: [], study_phrases: [],
                 phrases_used: [{ japanese: "ラテをください", romaji: "Rate o kudasai", english: "A latte, please" }] }
    2.times { @visit.save_feedback!(feedback) }

    assert_equal ["ラテをください"], @visit.used_phrases.pluck(:japanese)
    assert @visit.reload.feedback_ready?
    assert_equal "Nice", @visit.feedback_summary
    assert_equal({ "summary" => "Nice", "went_well" => [], "to_improve" => [], "conversation" => [],
                   "study_phrases" => [] }, @visit.feedback)
  end

  test "no feedback yet: an empty summary and empty lists" do
    assert_nil @visit.feedback_summary
    assert_equal [], @visit.feedback_items("went_well")
  end

  test "recordings the transcriber takes: audio from any browser, not empty, not too big" do
    assert Visit.acceptable_recording?(recording_upload)
    %w[audio/mp4 audio/ogg video/webm].each do |type|
      assert Visit.acceptable_recording?(recording_upload(content_type: type)), type
    end
    assert_not Visit.acceptable_recording?(recording_upload(content_type: "text/html"))
    assert_not Visit.acceptable_recording?(recording_upload(content_type: "video/quicktime"))
    assert_not Visit.acceptable_recording?("conversation.webm")
    assert_not Visit.acceptable_recording?(nil)

    big = recording_upload
    big.define_singleton_method(:size) { VisitFeedback::RECORDING_MAX_SIZE + 1 }
    assert_not Visit.acceptable_recording?(big)
  end

  test "the practice log: the practice chat and what was typed, in order, without the review chat" do
    first = @visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ")
    typed = @visit.messages.wish.create!(role: "user", content: "Iced")
    @visit.messages.review.create!(role: "user", content: "What was that?")

    assert_equal [first, typed], @visit.practice_log.to_a
  end
end

class VisitMissionPhrasesTest < ActiveSupport::TestCase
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

  test "keep_place_phrases also copies the user's own added phrases there, and nobody else's" do
    visit = users(:traveller).visits.create!(place: places(:cafe), mission: true)
    elsewhere = visits(:konbini_ready).phrases.create!(source: :heard, speaker: :staff, japanese: "温めますか？")
    theirs = users(:other_traveller).visits.create!(place: places(:cafe))
                                    .phrases.create!(source: :heard, speaker: :staff, japanese: "お箸はいりますか？")
    # cafe_hot is a kept copy (prepped), not a phrase the user added
    own_ids = [phrases(:earlier_cafe_phrase), phrases(:cafe_hot), elsewhere, theirs].map(&:id)

    visit.keep_place_phrases([place_phrases(:cafe_order).id], own_ids)

    assert_equal %w[ラテをください レシートをください], visit.mission_phrases.map(&:japanese)
    copy = visit.mission_phrases.last
    assert copy.prepped?
    assert copy.staff?
    assert phrases(:earlier_cafe_phrase).reload.heard? # the original stays where it was
  end

  test "keep_place_phrases with only the user's own phrases chosen keeps just those, no default picks" do
    visit = users(:traveller).visits.create!(place: places(:cafe), mission: true)
    visit.keep_place_phrases([], [phrases(:earlier_cafe_phrase).id])
    assert_equal %w[レシートをください], visit.mission_phrases.map(&:japanese)
  end

  test "a phrase the user added that's also a starter phrase, ticked in both lists, is kept once" do
    visit = users(:traveller).visits.create!(place: places(:cafe), mission: true)
    own = visits(:cafe_earlier).phrases.create!(source: :heard, speaker: :staff, japanese: "いらっしゃいませ",
                                                english: "Welcome!")

    visit.keep_place_phrases([place_phrases(:cafe_greeting).id], [own.id, phrases(:earlier_cafe_phrase).id])
    assert_equal %w[いらっしゃいませ レシートをください], visit.mission_phrases.map(&:japanese)
    assert_equal "Welcome", visit.mission_phrases.first.english # the starter's copy

    visit.change_mission_phrases!([place_phrases(:cafe_greeting).id], [own.id])
    assert_equal %w[いらっしゃいませ], visit.mission_phrases.map(&:japanese)
  end

  test "kept_own_phrase_ids: the user's own phrases the mission kept, matched on all their text" do
    english_only = visits(:cafe_earlier).phrases.create!(source: :manual, english: "Extra hot, please")
    visit = users(:traveller).start_mission!(places(:cafe), [],
                                             own_phrase_ids: [phrases(:heard_phrase).id, english_only.id])
    own = [phrases(:heard_phrase), phrases(:manual_phrase), english_only]

    assert_equal [phrases(:heard_phrase).id, english_only.id], visit.kept_own_phrase_ids(own)
  end

  test "changing the mission's phrases keeps the user's own ticked phrases too" do
    visit = users(:traveller).start_mission!(places(:cafe))

    visit.change_mission_phrases!([place_phrases(:cafe_greeting).id], [phrases(:earlier_cafe_phrase).id])

    assert_equal %w[いらっしゃいませ レシートをください], visit.mission_phrases.map(&:japanese)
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

class VisitPracticeChatTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { @visit = users(:newcomer).visits.create!(place: places(:cafe)) }

  test "an empty chat asks for its first line once, claiming it" do
    assert_enqueued_jobs 1, only: PracticeMessageJob do
      @visit.start_practice_later
      @visit.start_practice_later
    end
    assert_enqueued_with(job: PracticeMessageJob, args: [@visit])
    assert @visit.reload.practice_starting?
  end

  test "two page views at once start one job" do
    first = Visit.find(@visit.id)
    second = Visit.find(@visit.id) # loaded before the first one claimed

    assert_enqueued_jobs 1, only: PracticeMessageJob do
      first.start_practice_later
      second.start_practice_later
    end
  end

  test "a chat that has started asks for nothing" do
    @visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ", translation: "Welcome")

    assert_no_enqueued_jobs(only: PracticeMessageJob) { @visit.start_practice_later }
    assert_nil @visit.reload.practice_starting_since
  end

  test "a claim let go (the first line failed) or gone stale (its job died) is asked for again" do
    @visit.start_practice_later
    @visit.update_column(:practice_starting_since, nil) # as PracticeMessageJob lets go of it
    assert_enqueued_jobs(1, only: PracticeMessageJob) { @visit.start_practice_later }

    travel PracticeChat::FIRST_LINE_TIMEOUT + 1.second do
      assert_not @visit.practice_starting?
      assert_enqueued_jobs(1, only: PracticeMessageJob) { @visit.start_practice_later }
    end
  end

  test "restarting the practice empties the chat, keeps what was typed, and claims the first line" do
    @visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ", translation: "Welcome")
    @visit.messages.wish.create!(role: "user", content: "I want it iced")
    @visit.update!(prep: { "choices" => [{ "japanese" => "はい" }] })

    @visit.restart_practice!

    assert_empty @visit.messages.prep
    assert_equal ["I want it iced"], @visit.messages.wish.pluck(:content)
    assert_equal({}, @visit.reload.prep)
    assert @visit.practice_starting?
    assert_no_enqueued_jobs(only: PracticeMessageJob) { @visit.start_practice_later } # the restart writes it
  end
end
