require "test_helper"

# The mission bar and the flow it drives: choose a place (with phrases) → Get ready (the mission
# page) → Listen (the listening page) → Feedback (the review page) → no mission again.
class MissionBarTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveJob::TestHelper

  setup do
    @cafe = places(:cafe)
    # The cafe's fixture phrases (arriving staff line, ordering customer line), plus a choosing-options
    # staff line and a paying customer line
    @for_here = @cafe.place_phrases.create!(position: 3, stage: :details, speaker: :staff,
                                            japanese: "店内でお召し上がりですか？",
                                            romaji: "Tennai de omeshiagari desu ka?", english: "Is that for here?")
    @card = @cafe.place_phrases.create!(position: 4, stage: :paying, speaker: :customer,
                                        japanese: "カードで払えますか？", romaji: "Kaado de haraemasu ka?",
                                        english: "Can I pay by card?")
    @user = users(:newcomer)
    sign_in @user
  end

  def start_mission(ids = [])
    @user.start_mission!(@cafe, ids)
  end

  # --- Choosing a place ---

  test "with no mission, the place page offers its phrases to keep and Choose this place" do
    get place_path(@cafe)

    assert_select "#mission-bar", text: /No mission yet/
    assert_select "#mission-bar .mission-steps", 0
    assert_select "[data-controller=phrase-picker] form#choose-place[action='#{place_visits_path(@cafe)}']" do
      assert_select "button[type=submit]", text: "Choose this place"
    end
    assert_select "h2", text: "Choose 3 phrases to keep"
    # Outside the form (form="choose-place"), and enabled by the phrase-picker controller
    assert_select "#place-phrases input[type=checkbox][name='place_phrase_ids[]'][form=choose-place][disabled]", 4
    assert_select "input[type=checkbox][value='#{@for_here.id}'] + label .japanese", text: "店内でお召し上がりですか？"
  end

  test "choosing 3 phrases starts the mission with them and stays on the place page, now without the button" do
    ids = [place_phrases(:cafe_order), @for_here, @card].map(&:id)

    assert_difference -> { @user.visits.count } => 1 do
      post place_visits_path(@cafe), params: { place_phrase_ids: ids }
    end

    visit = @user.visits.last
    assert_redirected_to place_path(@cafe)
    assert visit.active?
    assert_equal %w[ラテをください 店内でお召し上がりですか？ カードで払えますか？], visit.mission_phrases.map(&:japanese)
    assert visit.mission_phrases.all?(&:prepped?)
    assert_enqueued_with(job: MissionTitleJob, args: [visit])
    assert_enqueued_with(job: PracticeMessageJob, args: [visit])

    follow_redirect!
    assert_select "form#choose-place", 0
    assert_select "[data-controller=phrase-picker]", 0
    assert_select "#mission-bar .mission-kicker", text: "Test Cafe · Get ready"
    assert_select "#mission-bar a.mission-bar-btn[href='#{mission_visit_path(visit)}']", text: /Open/
  end

  test "choosing no phrases keeps the default picks: ordering and choosing options first" do
    post place_visits_path(@cafe)

    picks = @user.visits.last.mission_phrases.map(&:japanese)
    assert_equal %w[ラテをください 店内でお召し上がりですか？ いらっしゃいませ], picks
  end

  test "choosing only one or two phrases is turned away" do
    assert_no_difference -> { Visit.count } do
      post place_visits_path(@cafe), params: { place_phrase_ids: [@for_here.id, @card.id] }
    end
    assert_redirected_to place_path(@cafe)
    assert_match(/at least 3/, flash[:alert])
  end

  test "one mission at a time: elsewhere, the place page points to the current mission" do
    start_mission
    konbini = places(:konbini)

    get place_path(konbini)
    assert_select "form#choose-place", 0
    assert_select ".mission-elsewhere", text: /already on a mission at Test Cafe.*Swap place/m

    assert_no_difference -> { Visit.count } do
      post place_visits_path(konbini)
    end
    assert_redirected_to place_path(konbini)
  end

  # --- Get ready: the mission page ---

  test "Open shows the mission page: practice with AI, the phrases kept, start listening and swap place" do
    visit = start_mission([place_phrases(:cafe_order), @for_here, @card].map(&:id))

    get mission_visit_path(visit)

    assert_response :success
    assert_select "#mission-bar", 0 # this page is the bar opened up
    assert_select ".mission-sheet .mission-label", text: "Your mission"
    assert_select ".mission-sheet .mission-step.current", text: /Get ready/
    assert_select ".mission-sheet a.practice-ai-btn[href='#{visit_path(visit)}']", text: /Practice with AI/
    assert_select ".mission-phrases-title", text: "Your three phrases"
    assert_select ".mission-sheet .phrase-card .japanese", 3
    assert_select "form[action='#{ready_visit_path(visit)}'] button", text: "I'm here: start listening"
    assert_select "form[action='#{visit_path(visit)}'][data-turbo-confirm] input[name=_method][value=delete]"
    assert_select "form[action='#{visit_path(visit)}'] button", text: /Swap place/
  end

  test "the mission page of a visit past getting ready goes to its step's page" do
    visit = start_mission
    visit.ready!
    get mission_visit_path(visit)
    assert_redirected_to visit_path(visit)

    visit.completed!
    get mission_visit_path(visit)
    assert_redirected_to review_visit_path(visit)
  end

  test "Swap place clears the mission and its phrases and goes back to the map" do
    visit = start_mission

    assert_difference -> { Visit.count } => -1, -> { Phrase.count } => -3 do
      delete visit_path(visit)
    end
    assert_redirected_to places_path

    get place_path(@cafe)
    assert_select "#mission-bar", text: /No mission yet/
    assert_select "form#choose-place"
  end

  test "Swap place leaves a mission that's out listening alone" do
    visit = start_mission
    visit.ready!
    assert_no_difference -> { Visit.count } do
      delete visit_path(visit)
    end
  end

  test "another user's mission can't be swapped" do
    other = visits(:other_users_visit)
    other.active!
    delete visit_path(other)
    assert_response :not_found
    assert Visit.exists?(other.id)
  end

  # --- Listen ---

  test "I'm here: the listening page is the mission opened up at Listen, with Get ready ticked" do
    visit = start_mission
    patch ready_visit_path(visit)
    follow_redirect!

    assert_select "#mission-bar", 0
    assert_select ".listening .mission-kicker", text: "Mission · Listen"
    assert_select ".listening .mission-step", 3 # no Go step
    assert_select ".listening .mission-step.done", text: /Get ready/
    assert_select ".listening .mission-step.done .fa-check"
    assert_select ".listening .mission-step.current[aria-current=step]", text: /Listen/
    assert_select ".listening .mission-step.todo", text: /Feedback/
    assert_select "form[action='#{complete_visit_path(visit)}'] button", text: "Interaction over"
  end

  test "while listening, the bar on other pages opens the listening page" do
    visit = start_mission
    visit.ready!
    get place_path(@cafe)
    assert_select "#mission-bar a.mission-bar-btn[href='#{visit_path(visit)}']", text: /Open/
  end

  # --- Feedback ---

  test "on the review page the bar's Finish saves the review, standing in for Done" do
    visit = start_mission
    visit.completed!

    get review_visit_path(visit)

    assert_select "#mission-bar .mission-step.done", 2
    assert_select "#mission-bar .mission-step.current", text: /Feedback/
    assert_select "#mission-bar button[type=submit][form=review-form]", text: /Finish/
    assert_select "#review-actions button", 0
    # What mission_bar_controller.js ticks once Finish has saved
    assert_select "#mission-bar[data-controller=mission-bar]"
    assert_select "#mission-bar button[data-mission-bar-target=finish]"
    assert_select "#mission-bar .mission-step.current[data-mission-bar-target=currentStep]", text: /Feedback/

    patch visit_path(visit), params: { visit: { rating: "great" } }
    assert_redirected_to places_path
    get place_path(@cafe)
    assert_select "#mission-bar", text: /No mission yet/
  end

  test "a Finish without a rating shows the form's error and keeps Finish in the bar" do
    visit = start_mission
    visit.completed!

    patch visit_path(visit), params: { visit: { rating: "" } }, as: :turbo_stream

    assert_response :unprocessable_entity
    assert_select "turbo-stream[target='rating']", text: /Please choose how it went/
    assert_select "turbo-stream[target='review-actions'] #review-actions button", 0
  end

  test "while giving feedback, the bar on other pages links to the review" do
    visit = start_mission
    visit.completed!
    get place_path(@cafe)
    assert_select "#mission-bar a.mission-bar-btn[href='#{review_visit_path(visit)}']", text: /Finish/
  end

  test "unfinished visits from before the mission bar never show in it, and keep their own Done button" do
    old = visits(:cafe_ready)
    old.update!(user: @user, status: :completed)

    get review_visit_path(old)
    assert_select "#mission-bar", text: /No mission yet/
    assert_select "#review-actions button[type=submit][form=review-form]", text: "Done"
    assert_select "#mission-bar button[form=review-form]", 0
  end

  test "finishing a mission empties the bar, even with older unfinished visits around" do
    visits(:konbini_ready).update!(user: @user, status: :completed, created_at: 1.day.ago)
    visit = start_mission
    visit.completed!

    patch visit_path(visit), params: { visit: { rating: "great" } }
    get place_path(@cafe)

    assert_select "#mission-bar", text: /No mission yet/
    assert_select "form#choose-place"
  end

  # --- The mission's line ---

  test "the bar shows the default line and waits for the AI's, then shows the AI's" do
    visit = start_mission
    get place_path(@cafe)
    assert_select "#mission-bar .mission-title", text: Visit::DEFAULT_MISSION_TITLE
    assert_select "#mission-bar turbo-cable-stream-source", 1

    visit.update!(mission_title: "Order a latte")
    get place_path(@cafe)
    assert_select "#mission-bar .mission-title", text: "Order a latte"
    assert_select "#mission-bar turbo-cable-stream-source", 0
  end

  test "signed-out pages have no mission bar" do
    sign_out @user
    get new_user_session_path
    assert_select "#mission-bar", 0
  end
end
