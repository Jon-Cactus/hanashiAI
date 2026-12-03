require "test_helper"

class PracticeMessageJobTest < ActiveJob::TestCase
  include RubyLLM::TestHelper

  setup do
    @cafe = places(:cafe)
    @paying = @cafe.place_phrases.create!(position: 3, stage: :paying, speaker: :customer,
                                          japanese: "カードで払えますか？", romaji: "Kaado de haraemasu ka?",
                                          english: "Can I pay by card?")
    # Chose the order line only: the greeting and paying lines are the place's other phrases
    @visit = users(:newcomer).start_mission!(@cafe, [place_phrases(:cafe_order).id])
  end

  def reply(staff: "いらっしゃいませ")
    { staff_japanese: staff, staff_english: "Welcome",
      choices: [{ japanese: "ラテをください", romaji: "Rate o kudasai", english: "A latte, please" },
                { japanese: "はい", romaji: "Hai", english: "Yes" },
                { japanese: "すみません", romaji: "Sumimasen", english: "Excuse me" }] }.to_json
  end

  # Runs the job, keeping the chat it sends to the (stubbed) AI: [chat or nil if it asked none, broadcasts].
  # while_writing runs as the AI is asked.
  def run_job(wish = nil, restart_for: nil, while_writing: nil)
    chats = []
    original = RubyLLM.method(:chat)
    RubyLLM.define_singleton_method(:chat) do |*args, **options|
      chat = original.call(*args, **options)
      chat.define_singleton_method(:complete) do |*a, **o, &b|
        while_writing&.call
        super(*a, **o, &b)
      end
      chats << chat
      chat
    end
    streams = capture_turbo_stream_broadcasts([@visit, :practice_chat]) do
      PracticeMessageJob.perform_now(@visit, wish, restart_for: restart_for)
    end
    assert_operator chats.size, :<=, 1
    [chats.first, streams]
  ensure
    RubyLLM.define_singleton_method(:chat, original)
  end

  def instructions_sent(chat)
    chat.messages.select { |message| message.role == :system }.sole.content
  end

  test "the AI is told why the traveller is visiting: the mission's goal and the phrases they chose" do
    @visit.update!(mission_title: "Order a latte to go")
    stub_replies reply

    instructions = instructions_sent(run_job.first)

    assert_includes instructions, "The traveller's goal for this visit: Order a latte to go"
    assert_includes instructions, PracticePrompts::MISSION_RULES
    assert_includes instructions, "#{PracticePrompts::MISSION_RULES}- customer: ラテをください | Rate o kudasai | A latte, please"
  end

  test "the place's other phrases are there as secondary backup, without the chosen ones" do
    stub_replies reply

    instructions = instructions_sent(run_job.first)
    backup = instructions.split(PracticePrompts::BACKUP_PHRASES_RULES).last

    assert_includes instructions, PracticePrompts::BACKUP_PHRASES_RULES
    assert_operator instructions.index(PracticePrompts::MISSION_RULES), :<,
                    instructions.index(PracticePrompts::BACKUP_PHRASES_RULES)
    assert_equal "- staff (arriving): いらっしゃいませ | Irasshaimase | Welcome\n" \
                 "- customer (paying): カードで払えますか？ | Kaado de haraemasu ka? | Can I pay by card?", backup
    assert_not_includes instructions, PracticePrompts::PLACE_PHRASES_RULES
    assert_equal 1, instructions.scan("ラテをください").size # in the chosen phrases only
  end

  test "before MissionTitleJob has written the mission's line there's no goal, only the chosen phrases" do
    stub_replies reply

    instructions = instructions_sent(run_job.first)

    assert_not_includes instructions, "goal for this visit"
    assert_not_includes instructions, Visit::DEFAULT_MISSION_TITLE
    assert_includes instructions, "- customer: ラテをください | Rate o kudasai | A latte, please"
  end

  test "phrases changed since the last line: the next line follows the new ones" do
    @visit.change_mission_phrases!([@paying.id])
    stub_replies reply

    instructions = instructions_sent(run_job.first)

    assert_includes instructions, "#{PracticePrompts::MISSION_RULES}- customer: カードで払えますか？ | Kaado de haraemasu ka? | " \
                                  "Can I pay by card?"
    assert_includes instructions, "- customer (ordering): ラテをください | Rate o kudasai | A latte, please"
  end

  test "with no chosen phrases, the place's phrases lead the practice again, as the main list" do
    @visit.change_mission_phrases!([])
    stub_replies reply

    instructions = instructions_sent(run_job.first)

    assert_not_includes instructions, PracticePrompts::MISSION_RULES
    assert_not_includes instructions, PracticePrompts::BACKUP_PHRASES_RULES
    assert_includes instructions, "#{PracticePrompts::PLACE_PHRASES_RULES}- staff (arriving): いらっしゃいませ"
    assert_includes instructions, "- customer (ordering): ラテをください | Rate o kudasai | A latte, please"
    assert_includes instructions, "- customer (paying): カードで払えますか？"
  end

  test "with no chosen phrases, a goal is still passed on, before the place's phrases" do
    @visit.change_mission_phrases!([])
    @visit.update!(mission_title: "Order a drink")
    stub_replies reply

    instructions = instructions_sent(run_job.first)

    assert_operator instructions.index("The traveller's goal for this visit: Order a drink"), :<,
                    instructions.index(PracticePrompts::PLACE_PHRASES_RULES)
  end

  test "with no phrases at all (a place still writing its phrases), just the shop" do
    @visit = users(:newcomer).visits.create!(place: places(:konbini))
    stub_replies reply

    instructions = instructions_sent(run_job.first)

    assert_includes instructions, "The shop: Test Konbini"
    [PracticePrompts::MISSION_RULES, PracticePrompts::BACKUP_PHRASES_RULES, PracticePrompts::PLACE_PHRASES_RULES,
     "goal for this visit"].each { |text| assert_not_includes instructions, text }
  end

  test "the staff's line is saved and shown, with the 3 choices" do
    stub_replies reply

    _chat, streams = run_job

    message = @visit.messages.prep.sole
    assert_equal ["assistant", "いらっしゃいませ", "Welcome"], [message.role, message.content, message.translation]
    assert_equal %w[ラテをください はい すみません], @visit.reload.prep["choices"].pluck("japanese")
    assert_equal %w[remove append update], streams.map { |stream| stream["action"] }
  end

  test "what the user types still changes the choices: sent last, after the chat, with the mission in the instructions" do
    @visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ", translation: "Welcome")
    stub_replies reply

    chat, streams = run_job("Something iced, please")

    assert_equal "(The customer wants to say: Something iced, please)", chat.messages.select { _1.role == :user }.last.content
    instructions = instructions_sent(chat)
    assert_includes instructions, "What the customer wants comes before their mission and any phrase list below"
    assert_includes instructions, "- customer: ラテをください"
    assert_equal 1, @visit.messages.prep.count # only the choices change
    assert_equal ["update"], streams.map { |stream| stream["action"] }
  end

  # --- Phrases changed on the place page after the practice started ---

  def practise_a_little
    @visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ", translation: "Welcome")
    @visit.messages.wish.create!(role: "user", content: "I want it iced")
    @visit.messages.prep.create!(role: "user", content: "アイスラテをください", translation: "An iced latte, please")
    @visit.update!(prep: { "choices" => [{ "japanese" => "はい", "romaji" => "Hai", "english" => "Yes" }] })
  end

  test "new phrases: the practice starts over with a first line for them, keeping what was typed" do
    practise_a_little
    @visit.change_mission_phrases!([@paying.id])
    stub_replies reply(staff: "お会計はこちらです")

    chat, streams = run_job(restart_for: @visit.mission_phrases.ids)

    # The AI hears no old practice, and the new phrases as the mission
    assert_equal ["(The customer comes to you.)"], chat.messages.select { _1.role == :user }.map(&:content)
    assert_equal 1, chat.messages.count { _1.role == :assistant } # its own new line
    assert_includes instructions_sent(chat), "#{PracticePrompts::MISSION_RULES}- customer: カードで払えますか？"
    assert_equal ["お会計はこちらです"], @visit.messages.prep.pluck(:content)
    assert_equal ["I want it iced"], @visit.messages.wish.pluck(:content)
    assert_equal %w[ラテをください はい すみません], @visit.reload.prep["choices"].pluck("japanese")
    assert_nil @visit.practice_starting_since # claimed by the restart, let go with the first line
    # An open practice page: emptied to the typing bubble, then the new first line and its choices
    assert_equal [%w[update practice-messages], %w[update practice-choices], %w[remove practice-typing],
                  %w[append practice-messages], %w[update practice-choices]],
                 streams.map { |stream| [stream["action"], stream["target"]] }
    assert_includes streams.first.to_html, 'id="practice-typing"'
  end

  test "phrases changed again before the job runs: it leaves the chat to the later job, without asking the AI" do
    practise_a_little
    old_ids = @visit.mission_phrases.ids
    @visit.change_mission_phrases!([@paying.id])

    chat, streams = run_job(restart_for: old_ids)

    assert_nil chat
    assert_empty streams
    assert_equal 2, @visit.messages.prep.count
    assert_equal ["はい"], @visit.reload.prep["choices"].pluck("japanese")
  end

  test "phrases changed again while the AI writes: its first line isn't saved for the old phrases" do
    practise_a_little
    stub_replies reply

    _chat, streams = run_job(restart_for: @visit.mission_phrases.ids,
                             while_writing: -> { @visit.change_mission_phrases!([@paying.id]) })

    assert_empty @visit.messages.prep # the later job writes the first line for the new phrases
    assert_equal %w[practice-messages practice-choices], streams.map { |stream| stream["target"] }
  end

  test "a mission gone out to listen keeps its practice: it's part of the feedback now" do
    practise_a_little
    ids = @visit.mission_phrases.ids
    @visit.ready!

    chat, streams = run_job(restart_for: ids)

    assert_nil chat
    assert_empty streams
    assert_equal 2, @visit.messages.prep.count
  end

  # --- Never an empty chat ---

  test "the first line lets go of the claim on the chat" do
    @visit.update!(practice_starting_since: Time.current)
    stub_replies reply

    run_job

    assert_equal 1, @visit.messages.prep.count
    assert_nil @visit.reload.practice_starting_since
  end

  test "a first line that fails offers Try again and lets go of the claim, so the next page view asks again" do
    @visit.update!(practice_starting_since: Time.current)
    stub_replies RubyLLM::ServerError.new("down")

    _chat, streams = run_job

    assert_empty @visit.messages.prep
    assert_nil @visit.reload.practice_starting_since
    assert_equal %w[practice-typing practice-choices], streams.map { |stream| stream["target"] }
    assert_includes streams.last.to_html, "The AI couldn't start the conversation."
    assert_includes streams.last.to_html, %(href="#{Rails.application.routes.url_helpers.visit_path(@visit)}")
  end

  test "an answer the page can't show is a failure too, never an empty line" do
    ["[]", { staff_english: "Welcome", choices: [] }.to_json, { staff_japanese: "はい", choices: "はい" }.to_json,
     { staff_japanese: "", staff_english: "", choices: [] }.to_json].each do |answer|
      @visit.update!(practice_starting_since: Time.current)
      stub_replies answer

      _chat, streams = run_job

      assert_empty @visit.messages.prep, answer
      assert_nil @visit.reload.practice_starting_since, answer
      assert_includes streams.last.to_html, "Try again", answer
    end
  end

  test "a later line that fails leaves the chat as it was" do
    practise_a_little
    claimed_at = 10.minutes.ago.change(usec: 0)
    @visit.update!(practice_starting_since: claimed_at) # an old claim: the chat isn't empty anyway
    stub_replies RubyLLM::ServerError.new("down")

    _chat, streams = run_job

    assert_equal 2, @visit.messages.prep.count
    assert_equal claimed_at, @visit.reload.practice_starting_since
    assert_includes streams.last.to_html, "The AI couldn't answer. Please reload the page and try again."
  end

  test "two first lines asked for at once: the one that gets there first stays, the other is dropped" do
    stub_replies reply(staff: "こんにちは")

    _chat, streams = run_job(while_writing: lambda {
      @visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ", translation: "Welcome")
    })

    assert_equal ["いらっしゃいませ"], @visit.messages.prep.pluck(:content)
    assert_empty streams
  end

  test "a reply the user moved on from while the AI wrote is dropped: the newer one answers both" do
    practise_a_little
    stub_replies reply(staff: "かしこまりました")

    _chat, streams = run_job(while_writing: lambda {
      @visit.messages.prep.create!(role: "user", content: "ホットで", translation: "Hot")
    })

    assert_equal %w[user ホットで], @visit.messages.prep.order(:id).last.slice(:role, :content).values
    assert_empty streams
  end
end
