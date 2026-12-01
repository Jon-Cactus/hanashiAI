require "test_helper"

class VisitsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include RubyLLM::TestHelper

  setup do
    @user = users(:traveller)
    @visit = visits(:konbini_ready)
    sign_in @user
  end

  test "review page has the emoji rating, the phrases list, the suggestions frame and the chat" do
    get review_visit_path(@visit)
    assert_response :success
    assert_select "input[type=radio][name='visit[rating]']", 3
    %w[rough okay great].each { |rating| assert_select "input[type=radio][value='#{rating}']" }
    assert_select "label[for='rating_rough'] .rating-emoji", text: "😬"
    assert_select "label[for='rating_okay'] .rating-emoji", text: "😐"
    assert_select "label[for='rating_great'] .rating-emoji", text: "😆"
    assert_select "input[type=checkbox][value='#{phrases(:konbini_phrase_0).id}']"
    assert_select "turbo-frame#phrase-suggestions[src='#{phrase_suggestions_visit_path(@visit)}']"
    assert_select "form#chat-form[action='#{visit_review_messages_path(@visit)}']"
  end

  test "submitting the review saves the rating and used phrases and returns to the review page" do
    patch visit_path(@visit), params: { visit: { rating: "great", used_phrase_ids: [phrases(:konbini_phrase_0).id] } }

    assert_redirected_to review_visit_path(@visit)
    assert @visit.reload.completed?
    assert @visit.great?
    assert_equal ["フレーズ0"], @visit.used_phrases.pluck(:japanese)
  end

  test "after reviewing, the chosen emoji replaces the form and the chat stays" do
    patch visit_path(@visit), params: { visit: { rating: "rough" } }
    follow_redirect!

    assert_select "#rating .rating-saved .rating-emoji", text: "😬"
    assert_select "#rating a[href='#{visits_path}']"
    assert_select "input[name='visit[rating]']", 0
    assert_select "form#chat-form"
  end

  test "the review form has an optional notes box, saved with the review" do
    get review_visit_path(@visit)
    assert_select "textarea[name='visit[notes]'][maxlength='1000']"

    patch visit_path(@visit), params: { visit: { rating: "great", notes: "  Staff were very patient  " } }
    assert_equal "Staff were very patient", @visit.reload.notes
  end

  test "notes over 1000 characters re-render the form" do
    patch visit_path(@visit), params: { visit: { rating: "great", notes: "a" * 1001 } }
    assert_response :unprocessable_entity
    assert_not @visit.reload.reviewed?
    assert_select ".invalid-feedback, .text-danger", text: /too long/
  end

  test "a review without a rating re-renders the form, keeping the ticks" do
    ticked = phrases(:konbini_phrase_0).id
    patch visit_path(@visit), params: { visit: { used_phrase_ids: [ticked] } }

    assert_response :unprocessable_entity
    assert_not @visit.reload.reviewed?
    assert_select "#rating", text: /Please choose how it went/
    assert_select "input[type=checkbox][value='#{ticked}'][checked]"
  end

  test "the save button sits at the bottom, under the chat, and submits the rating form" do
    get review_visit_path(@visit)
    assert_select "form#review-form[action='#{visit_path(@visit)}']"
    assert_select "form#review-form button[type=submit]", 0
    assert_select "#chat ~ #review-actions button[type=submit][form='review-form']", text: "Done"
  end

  test "submitting with Turbo swaps only the form and the save button" do
    patch visit_path(@visit), params: { visit: { rating: "okay" } }, as: :turbo_stream

    assert_response :success
    assert @visit.reload.completed?
    assert_select "turbo-stream[action='update'][target='rating'] .rating-emoji", text: "😐"
    assert_select "turbo-stream[action='replace'][target='review-actions'] a[href='#{place_path(@visit.place)}']"
    assert_select "turbo-stream[action='replace'][target='review-actions'] a[href='#{visit_path(@visit)}']"
    assert_select "turbo-stream[target='phrase-suggestions']", 0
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

  test "the review list scrolls and includes the place's key phrases, which can be ticked as used" do
    visit = visits(:cafe_ready)
    get review_visit_path(visit)
    assert_select ".phrase-choices input[name='visit[used_place_phrase_ids][]'][value='#{place_phrases(:cafe_greeting).id}']"

    patch visit_path(visit), params: { visit: { rating: "great",
                                                used_place_phrase_ids: [place_phrases(:cafe_greeting).id] } }
    assert_nil visit.phrases.find_by(japanese: "いらっしゃいませ") # recorded as used, not saved as a phrase
    assert_equal ["いらっしゃいませ"], visit.used_phrases.pluck(:japanese)
  end

  test "phrase suggestions come from the AI with Add buttons" do
    stub_replies({ phrases: [{ japanese: "温めますか？", romaji: "Atatamemasu ka?", english: "Shall I heat it up?" },
                             { japanese: "フレーズ0", romaji: "Fureezu 0", english: "Phrase 0" }] }.to_json)

    get phrase_suggestions_visit_path(@visit)

    assert_response :success
    assert_select "turbo-frame#phrase-suggestions"
    assert_select "#suggestion_0 form[action='#{visit_phrases_path(@visit)}']"
    assert_select "#suggestion_1 .added" # フレーズ0 is already one of this visit's phrases
  end

  test "suggestions degrade gracefully when the AI is unavailable" do
    stub_replies RubyLLM::ServerError.new("down")
    get phrase_suggestions_visit_path(@visit)
    assert_response :success
    assert_select "turbo-frame#phrase-suggestions p", text: /aren't available/
  end

  test "the visit details show the emoji, the phrases used and the phrases added" do
    visit = visits(:cafe_ready)
    visit.complete_review!(rating: "great", used_phrase_ids: [phrases(:cafe_hot).id])
    get visit_path(visit)

    assert_select ".rating-saved .rating-emoji", text: "😆"
    assert_select "h4:contains('Phrases you used') + .phrase-card .english", text: "Hot, please"
    assert_select ".phrase-card .english", text: "Would you like a bag?" # heard_phrase: added
    assert_select ".phrase-card .english", text: "Is this seat free?", count: 0 # manual, not used
    assert_select "a[href='#{study_path}']"
    assert_select "a[href='#{visits_path}']"
    assert_select ".added-phrase a[href='#{edit_phrase_path(phrases(:heard_phrase))}']"
    assert_select ".added-phrase form[action='#{phrase_path(phrases(:heard_phrase))}'][data-turbo-confirm]"
  end

  test "the visit details show the notes" do
    visit = visits(:cafe_ready)
    visit.complete_review!(rating: "great", notes: "Staff were very patient")
    get visit_path(visit)
    assert_select ".visit-notes p", text: "Staff were very patient"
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

  test "history cards show how many phrases were used and added, and the notes" do
    visit = visits(:cafe_ready)
    visit.complete_review!(rating: "okay", notes: "They asked about a point card. " * 5,
                           used_phrase_ids: [phrases(:cafe_hot).id, phrases(:manual_phrase).id])
    get visits_path

    assert_select "a.history-card[href='#{visit_path(visit)}'] .history-summary", text: /2 used · 1 added/
    assert_select "a.history-card[href='#{visit_path(visit)}'] .history-notes", text: /\AThey asked.*\.\.\.\z/
    assert_select "a.history-card[href='#{visit_path(visits(:cafe_earlier))}'] .history-summary",
                  text: /0 used · 1 added/
    assert_select "a.history-card[href='#{visit_path(visits(:cafe_earlier))}'] .history-notes", 0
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

  test "I'm ready! marks the visit ready and shows the listening page" do
    @visit.active!
    patch ready_visit_path(@visit)

    assert_redirected_to visit_path(@visit)
    assert @visit.reload.ready?
    follow_redirect!
    assert_select ".listening-text", text: "You shouldn't be looking at me"
    assert_select "form[action='#{complete_visit_path(@visit)}']"
  end

  test "Interaction over completes the visit and goes to the review" do
    patch complete_visit_path(@visit)

    assert_redirected_to review_visit_path(@visit)
    assert @visit.reload.completed?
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
