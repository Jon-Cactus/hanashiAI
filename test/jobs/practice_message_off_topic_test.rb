require "test_helper"

# Something this shop doesn't sell (a burger in a coffee shop): neither bubble gets a "+"
class PracticeMessageOffTopicTest < ActiveJob::TestCase
  include RubyLLM::TestHelper

  setup do
    @visit = users(:newcomer).start_mission!(places(:cafe))
    @burger = @visit.messages.create!(role: "user", content: "I want a burger", purpose: :prep)
  end

  def ai_answer(off_topic:)
    { off_topic: off_topic, staff_japanese: "申し訳ございません。", staff_english: "I'm sorry.",
      choices: [{ japanese: "はい。", romaji: "Hai.", english: "Yes." }] }.to_json
  end

  test "an off-topic line is marked, and both bubbles lose their +" do
    stub_replies ai_answer(off_topic: true)

    PracticeMessageJob.perform_now(@visit)

    assert @burger.reload.off_topic?
    assert @visit.messages.where(role: "assistant").last.off_topic?
  end

  test "the customer's bubble is redrawn after the AI answers" do
    stub_replies ai_answer(off_topic: false)

    streams = capture_turbo_stream_broadcasts([@visit, :practice_chat]) { PracticeMessageJob.perform_now(@visit) }

    assert_not @burger.reload.off_topic?
    assert(streams.any? { |stream| stream["action"] == "replace" && stream["target"] == "message_#{@burger.id}" })
  end
end
