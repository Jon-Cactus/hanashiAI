require "test_helper"

class VisitsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include RubyLLM::TestHelper
  include ActiveJob::TestHelper

  setup do
    @user = users(:traveller)
    @visit = visits(:konbini_ready)
    sign_in @user
  end

  # The feedback as VisitFeedbackJob saves it
  def give_feedback(visit, **changes)
    visit.update!(status: :completed, feedback_status: :pending)
    visit.save_feedback!({
      summary: "You ordered your latte smoothly.", went_well: ["You greeted the staff"],
      to_improve: ["Say 袋は大丈夫です to turn down a bag"],
      conversation: [{ speaker: "staff", japanese: "いらっしゃいませ", english: "Welcome" },
                     { speaker: "traveller", japanese: "ホットでお願いします", english: "Hot, please" }],
      phrases_used: [{ japanese: "ホットでお願いします", romaji: "Hotto de onegaishimasu", english: "Hot, please" }],
      study_phrases: [{ japanese: "店内でお召し上がりですか？", romaji: "Tennai de omeshiagari desu ka?",
                        english: "Is that for here?" },
                      { japanese: "袋はご利用ですか？", romaji: "Fukuro wa goriyou desu ka?",
                        english: "Would you like a bag?" }]
    }.merge(changes))
  end

  test "review page: the emoji rating, the feedback, the conversation, the prep, the study picks and the chat" do
    get review_visit_path(@visit)
    assert_response :success
    assert_select "input[type=radio][name='visit[rating]']", 3
    %w[rough okay great].each { |rating| assert_select "input[type=radio][value='#{rating}']" }
    assert_select "label[for='rating_rough'] .rating-emoji", text: "😬"
    assert_select "label[for='rating_okay'] .rating-emoji", text: "😐"
    assert_select "label[for='rating_great'] .rating-emoji", text: "😆"
    assert_select "#review-form input[type=checkbox]", 0 # no "Which phrases did you use?": the recording says
    assert_select "body", text: /Which phrases did you use/, count: 0
    %w[feedback conversation prep study chat].each { |id| assert_select "section##{id}" }
    assert_select "#feedback #visit-feedback"
    assert_select "#conversation #visit-conversation"
    assert_select "#study #study-picks"
    assert_select "turbo-cable-stream-source", 2 # the feedback's and the chat's
    assert_select "form#chat-form[action='#{visit_review_messages_path(@visit)}']"
  end

  test "while the feedback is written, the page says so and waits for it" do
    @visit.update!(status: :completed, feedback_status: :processing)
    get review_visit_path(@visit)

    assert_select "#visit-feedback", text: /Looking over your practice/
    assert_select "#visit-conversation", text: /didn't record this visit/
    assert_select "#conversation details", 0 # nothing to hide without a recording
    assert_select "#study-picks", text: /Picking phrases/

    @visit.update!(recording: recording_upload)
    get review_visit_path(@visit)
    assert_select "#visit-feedback", text: /Listening back to your conversation/
    assert_select "#visit-conversation", text: /Writing out what was said/
    assert_select "#conversation audio.visit-recording[src]"
    assert_select "#conversation details audio", 0 # the recording stays in view
    assert_select "#conversation details.toggle-panel:not([open]) #visit-conversation" # what was said is hidden
  end

  test "the written feedback: how it went, the conversation, the chosen phrases used or not, phrases to add" do
    visit = visits(:cafe_ready)
    visit.update!(recording: recording_upload)
    visit.phrases.where(id: phrases(:cafe_hot)).update_all(source: Phrase.sources[:prepped])
    give_feedback(visit)

    get review_visit_path(visit)

    assert_select "#visit-feedback .feedback-summary", text: "You ordered your latte smoothly."
    assert_select "#visit-feedback .went-well li", text: "You greeted the staff"
    assert_select "#visit-feedback .to-improve li", text: /袋は大丈夫です/
    assert_select "#visit-conversation .conversation-line.from-staff .japanese", text: "いらっしゃいませ"
    assert_select "#visit-conversation .conversation-line.from-you .japanese", text: "ホットでお願いします"
    assert_select "#visit-chosen-phrases .chosen-phrase", 1
    assert_select "#visit-chosen-phrases .chosen-phrase .chosen-badge.used", text: /Used/
    assert_select "#study-picks .phrase-card", 2
    assert_select "#study-picks p + .phrase-card form.study-btn-form[action='#{phrases_path}']" \
                  " input[name='phrase[japanese]'][value=?]", "店内でお召し上がりですか？"
    assert_select "#study-picks .phrase-card:last-child .study-btn.on-list" # 袋はご利用ですか？: heard_phrase
  end

  # The same study button on every phrase the review shows, each sent from the visit
  test "every phrase on the review can go on the study list, with the same button" do
    visit = visits(:cafe_ready)
    visit.update!(recording: recording_upload)
    visit.phrases.where(id: phrases(:cafe_hot)).update_all(source: Phrase.sources[:prepped])
    visit.messages.prep.create!(role: "assistant", content: "ご注文は？", translation: "Your order?")
    give_feedback(visit)

    get review_visit_path(visit)

    button = "form.study-btn-form[action='#{phrases_path}'] input[name=visit_id][value='#{visit.id}']"
    assert_select "#visit-conversation .conversation-line.from-staff #{button}" # いらっしゃいませ
    assert_select "#visit-conversation .conversation-line.from-you input[name='phrase[speaker]'][value=customer]"
    assert_select "#visit-chosen-phrases .chosen-phrase #{button}" # ホットでお願いします, a mission's copy
    assert_select "#prep .conversation-line.from-staff #{button}" # the practice chat's line
    assert_select "#study-picks #{button}"
    # One phrase, one key: the conversation's ホットでお願いします and the chosen one flip together
    key = ApplicationController.helpers.study_key("ホットでお願いします")
    assert_select ".study-slot.#{key}", 2
  end

  test "the visit details' used and added phrases have the study button too" do
    visit = visits(:cafe_ready)
    visit.update!(recording: recording_upload)
    give_feedback(visit)
    visit.complete_review!(rating: "great")
    get visit_path(visit)

    assert_select "#visit-used-phrases .phrase-card form.study-btn-form[action='#{phrases_path}']" # Hot, please
    assert_select ".added-phrase .phrase-card .study-btn.on-list", 2 # heard_phrase and manual_phrase
    assert_select "#visit-conversation .study-slot", 2
  end

  test "a chosen phrase the recording didn't catch is marked Not used" do
    visit = visits(:cafe_ready)
    visit.update!(recording: recording_upload)
    visit.phrases.where(id: phrases(:cafe_hot)).update_all(source: Phrase.sources[:prepped])
    give_feedback(visit, phrases_used: [])

    get review_visit_path(visit)
    assert_select "#visit-chosen-phrases .chosen-badge", text: "Not used"
  end

  test "the prep shows what the user typed in practice and the practice chat" do
    @visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ", translation: "Welcome")
    @visit.messages.wish.create!(role: "user", content: "I want it iced")
    get review_visit_path(@visit)

    assert_select "#prep .practice-wishes li", text: "“I want it iced”"
    assert_select "#prep > details.toggle-panel:not([open]) .practice-wishes" # all of the prep is hidden
    assert_select "#prep details.toggle-panel details.toggle-panel .conversation-line.from-staff .english",
                  text: "Welcome"
  end

  test "with nothing chosen or practised, the prep just says so" do
    @visit.phrases.prepped.destroy_all
    @visit.messages.where(purpose: %i[prep wish]).destroy_all
    get review_visit_path(@visit)

    assert_select "#prep details", 0
    assert_select "#prep", text: /didn't practise with the AI/
  end

  test "failed feedback offers Try again" do
    @visit.update!(status: :completed, feedback_status: :failed)
    get review_visit_path(@visit)

    assert_select "#visit-feedback form[action='#{visit_feedback_path(@visit)}'] button", text: /Try again/
  end

  test "submitting the review saves the rating and goes on to the places map" do
    patch visit_path(@visit), params: { visit: { rating: "great" } }

    assert_redirected_to places_path
    assert @visit.reload.completed?
    assert @visit.great?
  end

  test "after reviewing, the chosen emoji replaces the form and the chat stays" do
    patch visit_path(@visit), params: { visit: { rating: "rough" } }
    get review_visit_path(@visit)

    assert_select "#rating .rating-saved .rating-emoji", text: "😬"
    assert_select "#rating a[href='#{visits_path}']"
    assert_select "input[name='visit[rating]']", 0
    assert_select "form#chat-form"
  end

  test "a review without a rating re-renders the form" do
    patch visit_path(@visit), params: { visit: { rating: "" } }

    assert_response :unprocessable_entity
    assert_not @visit.reload.reviewed?
    assert_select "#rating", text: /Please choose how it went/
  end

  test "the save button sits at the bottom, under the chat, and submits the rating form" do
    get review_visit_path(@visit)
    assert_select "form#review-form[action='#{visit_path(@visit)}']"
    assert_select "form#review-form button[type=submit]", 0
    assert_select "#chat ~ #review-actions button[type=submit][form='review-form']", text: "Done"
  end

  test "saving with Turbo also goes on to the places map" do
    patch visit_path(@visit), params: { visit: { rating: "okay" } }, as: :turbo_stream

    assert_redirected_to places_path
    assert_response :see_other
    assert @visit.reload.completed?
  end

  test "an incomplete Turbo submission shows the form again with its errors" do
    patch visit_path(@visit), params: { visit: { rating: "" } }, as: :turbo_stream

    assert_response :unprocessable_entity
    assert_select "turbo-stream[target='rating'] form#review-form", text: /Please choose how it went/
    assert_select "turbo-stream[target='review-actions'] button[form='review-form']"
  end

  test "a reviewed visit's page links back to the place" do
    @visit.complete_review!(rating: "great")
    get review_visit_path(@visit)
    assert_select "#review-actions a[href='#{place_path(@visit.place)}']", text: /Back to Test Konbini/
    assert_select "#review-actions button", 0
  end

  test "the review page shows earlier chat messages" do
    @visit.messages.create!(purpose: :review, role: "assistant", content: "What was the staff member holding?")
    @visit.messages.create!(purpose: :prep, role: "assistant", content: "Prep chat message")

    get review_visit_path(@visit)
    assert_select ".chat-bubble", text: /staff member holding/
    assert_select ".chat-bubble", text: /Prep chat message/, count: 0
  end

  test "the visit details show the emoji, the feedback, the recording, the phrases used and the phrases added" do
    visit = visits(:cafe_ready)
    visit.update!(recording: recording_upload)
    give_feedback(visit)
    visit.complete_review!(rating: "great")
    get visit_path(visit)

    assert_select ".rating-saved .rating-emoji", text: "😆"
    assert_select "#visit-feedback .feedback-summary", text: "You ordered your latte smoothly."
    assert_select "audio.visit-recording[src][data-controller=audio-duration]"
    assert_select "#visit-conversation .conversation-line", 2
    assert_select "turbo-cable-stream-source"
    assert_select "#visit-used-phrases h4:contains('Phrases you used') + .phrase-card .english", text: "Hot, please"
    assert_select ".added-phrase .phrase-card .english", text: "Would you like a bag?" # heard_phrase: added
    assert_select ".added-phrase .phrase-card .english", text: "Is this seat free?" # manual_phrase: added
    assert_select "a[href='#{study_path}']"
    assert_select "a[href='#{visits_path}']"
    assert_select ".added-phrase a[href='#{edit_phrase_path(phrases(:heard_phrase))}']"
    assert_select ".added-phrase form[action='#{phrase_path(phrases(:heard_phrase))}'][data-turbo-confirm]"
    assert_select "a[href='#{review_visit_path(visit, anchor: 'study')}']", text: "Add phrases you heard"
  end

  test "the visit details of a visit without recording or feedback" do
    @visit.complete_review!(rating: "okay")
    get visit_path(@visit)

    assert_select "audio", 0
    assert_select "#visit-feedback form[action='#{visit_feedback_path(@visit)}'] button", text: /Get feedback/
    assert_select "#visit-used-phrases", text: /Record your visit to see which phrases you used/
  end

  test "the visit history groups visits by place, the latest place first, each linking to its details" do
    visits(:konbini_ready).complete_review!(rating: "rough")
    get visits_path

    assert_response :success
    assert_select ".history-group", 2
    assert_select ".history-group:first-of-type .history-place", text: /Test Konbini/
    assert_select ".history-group:first-of-type a.history-card[href='#{visit_path(visits(:konbini_ready))}'] " \
                  ".rating-emoji", text: "😬"
    assert_select ".history-group:last-of-type a.history-card[href='#{visit_path(visits(:cafe_earlier))}']"
    assert_select "a.history-card[href='#{visit_path(visits(:cafe_ready))}']", 0 # not reviewed yet
  end

  test "history cards show how many phrases were used and added" do
    visit = visits(:cafe_ready)
    visit.update!(recording: recording_upload)
    give_feedback(visit, phrases_used: [{ japanese: "ラテ", romaji: "Rate", english: "Latte" },
                                        { japanese: "ホット", romaji: "Hotto", english: "Hot" }])
    visit.complete_review!(rating: "okay")
    get visits_path

    assert_select "a.history-card[href='#{visit_path(visit)}'] .history-summary", text: /2 used · 2 added/
    assert_select "a.history-card[href='#{visit_path(visits(:cafe_earlier))}'] .history-summary",
                  text: /0 used · 1 added/
  end

  test "the visit history is linked from the profile menu" do
    get visits_path
    assert_select ".dropdown-menu a[href='#{visits_path}']", text: "Visit history"
  end

  test "the visit history doesn't show other users' visits" do
    visits(:other_users_visit).complete_review!(rating: "great")
    get visits_path
    assert_select "a.history-card[href='#{visit_path(visits(:other_users_visit))}']", 0
  end

  test "an unreviewed visit's summary links to the review" do
    @visit.completed!
    get visit_path(@visit)
    assert_select "a[href='#{review_visit_path(@visit)}']"
  end

  # --- The study button in the practice chat and on the mission page ---

  test "the practice chat's lines and quick responses have the study button, sent from the visit" do
    visit = @user.start_mission!(places(:cafe))
    visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ", translation: "Welcome")
    visit.messages.prep.create!(role: "user", content: "ラテをください", translation: "A latte, please")
    visit.messages.prep.create!(role: "user", content: "宇宙の話", translation: "About space", off_topic: true)
    visit.update!(prep: { "choices" => [{ "japanese" => "ホットで", "romaji" => "Hotto de", "english" => "Hot" }] })

    get visit_path(visit)

    button = "form.study-btn-form[action='#{phrases_path}'] input[name=visit_id][value='#{visit.id}']"
    assert_select ".bubble-row.staff .bubble-actions #{button}", 1
    assert_select ".bubble-row.user .bubble-actions #{button}", 1 # not the off-topic line
    assert_select ".bubble-row.user .bubble-actions input[name='phrase[speaker]'][value=customer]"
    assert_select "#practice-choices .choice-row #{button}", 1
    assert_select "#practice-choices .choice-row input[name='phrase[romaji]'][value='Hotto de']"
  end

  test "the mission page's phrases have the study button, sent from the mission" do
    visit = @user.start_mission!(places(:cafe), [place_phrases(:cafe_greeting).id, place_phrases(:cafe_order).id])
    get mission_visit_path(visit)
    assert_select ".place-phrases .phrase-card form.study-btn-form input[name=visit_id][value='#{visit.id}']", 2
  end

  # --- The practice chat is never empty ---

  test "the practice page of an empty chat asks for its first line, once" do
    visit = @user.visits.create!(place: places(:cafe))

    assert_enqueued_jobs 1, only: PracticeMessageJob do
      get visit_path(visit)
      get visit_path(visit) # a reload while it's being written
    end
    assert_select "#practice-messages #practice-typing"
  end

  test "a first line that failed is asked for again by Try again (the page again), then shown" do
    post place_visits_path(places(:cafe)) # the default picks
    visit = @user.visits.order(:id).last
    stub_replies RubyLLM::ServerError.new("down")
    perform_enqueued_jobs(only: PracticeMessageJob)
    assert_empty visit.messages.prep

    assert_enqueued_with(job: PracticeMessageJob, args: [visit]) { get visit_path(visit) }
    assert_select "#practice-typing"

    stub_replies({ staff_japanese: "いらっしゃいませ", staff_english: "Welcome",
                   choices: [{ japanese: "ラテをください", romaji: "Rate o kudasai", english: "A latte, please" }] }.to_json)
    perform_enqueued_jobs(only: PracticeMessageJob)
    assert_no_enqueued_jobs(only: PracticeMessageJob) { get visit_path(visit) }
    assert_select "#practice-typing", 0
    assert_select "#practice-messages .bubble", text: /いらっしゃいませ/
    assert_select "#practice-choices .choice .japanese", text: "ラテをください"
  end

  test "a chat that has started, or a visit out listening, asks for nothing" do
    visit = @user.visits.create!(place: places(:cafe))
    visit.messages.prep.create!(role: "assistant", content: "いらっしゃいませ", translation: "Welcome")

    assert_no_enqueued_jobs only: PracticeMessageJob do
      get visit_path(visit)
      get visit_path(@visit) # ready: the listening page
    end
    assert_nil visit.reload.practice_starting_since
  end

  test "I'm ready! marks the visit ready and shows the listening page" do
    @visit.active!
    patch ready_visit_path(@visit)

    assert_redirected_to visit_path(@visit)
    assert @visit.reload.ready?
    follow_redirect!
    assert_select ".listening[data-controller=recorder][data-state=idle]"
    assert_select ".listening[data-recorder-url-value='#{visit_recording_path(@visit)}']"
    assert_select "button.record-btn[data-action='recorder#toggle']"
    assert_select ".record-title", text: /Record your conversation/
    assert_select "form[action='#{complete_visit_path(@visit)}'] button", text: "Finish without recording"
  end

  test "Finish without recording completes the visit, asks for feedback on the practice and goes to the review" do
    assert_enqueued_with(job: VisitFeedbackJob, args: [@visit]) { patch complete_visit_path(@visit) }

    assert_redirected_to review_visit_path(@visit)
    assert @visit.reload.completed?
    assert @visit.feedback_pending?
    assert_not @visit.recording.attached?
  end

  test "Finish without recording twice asks for feedback once" do
    patch complete_visit_path(@visit)
    assert_no_enqueued_jobs(only: VisitFeedbackJob) { patch complete_visit_path(@visit) }
    assert_redirected_to review_visit_path(@visit)
  end

  test "what the user types into Something else? is kept for the feedback, not the practice chat" do
    @visit.active!
    assert_enqueued_with(job: PracticeMessageJob, args: [@visit, "I want it iced"]) do
      post wish_visit_path(@visit), params: { wish: "  I want it iced " }, as: :turbo_stream
    end

    assert_equal [["user", "I want it iced"]], @visit.messages.wish.pluck(:role, :content)
    assert_empty @visit.messages.prep
  end

  test "another user's visit can't be marked ready or completed" do
    other = visits(:other_users_visit)
    patch complete_visit_path(other)
    assert_response :not_found
    assert other.reload.ready?
  end

  test "another user's visit can't be viewed" do
    get review_visit_path(visits(:other_users_visit))
    assert_response :not_found
  end

  test "another user's visit can't be reviewed" do
    other = visits(:other_users_visit)
    patch visit_path(other), params: { visit: { rating: "great" } }
    assert_response :not_found
    assert_not other.reload.completed?
  end

  test "signed-out users are sent to sign in" do
    sign_out @user
    get review_visit_path(@visit)
    assert_redirected_to new_user_session_path
  end
end
