require "test_helper"

# The mission bar and the flow it drives: choose a place (with phrases) → Get ready (the mission
# page) → Listen (the listening page, recording the conversation) → Feedback (the review page, with
# the AI's feedback) → the map, with no mission again.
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
    assert_select "h2", text: "Choose 3 phrases to take with you"
    # Outside the form (form="choose-place"), and enabled by the phrase-picker controller
    assert_select "#place-phrases input[type=checkbox][name='place_phrase_ids[]'][form=choose-place][disabled]", 4
    assert_select "input[type=checkbox][value='#{@for_here.id}'] + label .japanese", text: "店内でお召し上がりですか？"
  end

  test "choosing 3 phrases starts the mission with them and stays on the place page, the button gone" do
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
    # No button any more: the same list, with the 3 kept phrases ticked (kept value), saved on each tap (saveUrl)
    assert_select "form#choose-place", 0
    assert_select "button[type=submit]", text: /Choose this place|Swap to this place/, count: 0
    assert_select "[data-controller=phrase-picker][data-action='change->phrase-picker#change']" \
                  "[data-phrase-picker-kept-value='#{ids.sort.to_json}']" \
                  "[data-phrase-picker-save-url-value='#{visit_mission_phrases_path(visit)}']" do
      assert_select "h2", text: "Choose 3 phrases to take with you"
      assert_select "[data-phrase-picker-target=status][role=status]"
      assert_select "#place-phrases input[type=checkbox][name='place_phrase_ids[]']", 4
    end
    assert_select ".mission-elsewhere", text: /Your mission is here\. Tap the phrases below to change them/
    assert_select "#mission-bar .mission-kicker", text: "Test Cafe · Get ready"
    assert_select "#mission-bar a.mission-bar-btn[href='#{mission_visit_path(visit)}'][data-mission-bar-target=open]",
                  text: /Open/
    # Tapping the bar's top (handle and steps) follows that Open link
    assert_select "#mission-bar .mission-bar-top.opens-mission[data-action='click->mission-bar#open'] .mission-steps"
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

  test "getting ready elsewhere: another place's page offers its phrases and Swap to this place" do
    start_mission
    konbini = places(:konbini)
    konbini.place_phrases.create!(position: 1, stage: :ordering, speaker: :customer,
                                  japanese: "これください", romaji: "Kore kudasai", english: "This, please")

    get place_path(konbini)

    assert_select ".mission-elsewhere", text: /already on a mission at Test Cafe/ do
      assert_select "a[href='#{place_path(@cafe)}']", text: "Test Cafe"
    end
    assert_select "[data-controller=phrase-picker] form#choose-place[action='#{place_visits_path(konbini)}']" \
                  "[data-turbo-confirm*='Your mission at Test Cafe']" do
      assert_select "input[type=hidden][name=swap][value='1']"
      assert_select "button[type=submit]", text: "Swap to this place"
    end
    assert_select "#place-phrases input[type=checkbox][name='place_phrase_ids[]'][form=choose-place]", 1
  end

  test "Swap to this place replaces the mission with one here, with the phrases chosen here" do
    old = start_mission
    konbini = places(:konbini)
    ids = Array.new(3) do |i|
      konbini.place_phrases.create!(position: i + 1, stage: :ordering, speaker: :customer,
                                    japanese: "フレーズ#{i}", romaji: "Fureezu #{i}", english: "Phrase #{i}").id
    end

    post place_visits_path(konbini), params: { swap: "1", place_phrase_ids: ids }

    assert_redirected_to place_path(konbini)
    assert_not Visit.exists?(old.id)
    mission = @user.current_mission
    assert_equal konbini, mission.place
    assert mission.active?
    assert_equal %w[フレーズ0 フレーズ1 フレーズ2], mission.mission_phrases.map(&:japanese)
    assert_enqueued_with(job: MissionTitleJob, args: [mission])

    follow_redirect!
    assert_select "#mission-bar .mission-kicker", text: "Test Konbini · Get ready"
    assert_select "form#choose-place", 0 # Swap to this place is gone too
    assert_select "[data-phrase-picker-save-url-value='#{visit_mission_phrases_path(mission)}']"
  end

  test "without Swap, choosing another place while on a mission starts nothing" do
    old = start_mission
    assert_no_difference -> { Visit.count } do
      post place_visits_path(places(:konbini))
    end
    assert_equal old, @user.current_mission
  end

  test "once out listening, another place's page can't swap: finish the mission first" do
    old = start_mission
    old.ready!
    konbini = places(:konbini)

    get place_path(konbini)
    assert_select "form#choose-place", 0
    assert_select ".mission-elsewhere", text: /already on a mission at Test Cafe.*Finish it/m

    assert_no_difference -> { Visit.count } do
      post place_visits_path(konbini), params: { swap: "1" }
    end
    assert old.reload.ready?
  end

  test "tapping a phrase saves the ticked phrases to the mission and answers with the mission bar" do
    visit = start_mission([place_phrases(:cafe_greeting), place_phrases(:cafe_order), @for_here].map(&:id))
    visit.update!(mission_title: "Order a latte for here")
    clear_enqueued_jobs

    freeze_time do
      assert_no_difference -> { Visit.count } do
        patch visit_mission_phrases_path(visit), as: :turbo_stream,
              params: { place_phrase_ids: [place_phrases(:cafe_order), @for_here, @card].map(&:id) }
      end

      assert_response :success
      assert_equal "text/vnd.turbo-stream.html", response.media_type
      visit.reload
      assert visit.active?
      assert_equal %w[ラテをください 店内でお召し上がりですか？ カードで払えますか？], visit.mission_phrases.map(&:japanese)
      assert_nil visit.mission_title
      # A new line and a practice chat starting over for the new phrases, a moment later (only the latest
      # tap's phrases get them)
      assert_enqueued_with(job: MissionTitleJob, args: [visit, visit.mission_phrases.ids],
                           at: MissionPhrasesController::SETTLE_DELAY.from_now)
      assert_enqueued_with(job: PracticeMessageJob, args: [visit, { restart_for: visit.mission_phrases.ids }],
                           at: MissionPhrasesController::SETTLE_DELAY.from_now)
    end
    # The bar, back to the default line and waiting for the new one
    assert_select "turbo-stream[action=replace][target=mission-bar] template" do
      assert_select "#mission-bar .mission-title", text: Visit::DEFAULT_MISSION_TITLE
      assert_select "#mission-bar turbo-cable-stream-source"
    end

    get mission_visit_path(visit)
    assert_select ".mission-sheet .phrase-card .japanese", 3
    assert_select ".mission-sheet .phrase-card .japanese", text: "カードで払えますか？"
  end

  test "taps in quick succession: every tap saves, the last one wins" do
    visit = start_mission([place_phrases(:cafe_order), @for_here, @card].map(&:id))
    four = [place_phrases(:cafe_greeting), place_phrases(:cafe_order), @for_here, @card].map(&:id)

    patch visit_mission_phrases_path(visit), as: :turbo_stream, params: { place_phrase_ids: four }
    patch visit_mission_phrases_path(visit), as: :turbo_stream, params: { place_phrase_ids: four - [@card.id] }

    assert_equal %w[いらっしゃいませ ラテをください 店内でお召し上がりですか？], visit.mission_phrases.map(&:japanese)
    assert_equal 3, visit.phrases.count # the earlier taps' phrases are gone
  end

  test "phrases can be taken off freely: fewer than 3, even none, are saved as ticked" do
    visit = start_mission([place_phrases(:cafe_order), @for_here, @card].map(&:id))

    patch visit_mission_phrases_path(visit), as: :turbo_stream, params: { place_phrase_ids: [@card.id] }
    assert_response :success
    assert_equal %w[カードで払えますか？], visit.mission_phrases.map(&:japanese)

    patch visit_mission_phrases_path(visit), as: :turbo_stream # nothing ticked: no place_phrase_ids at all
    assert_response :success
    assert_empty visit.mission_phrases # not the default picks
    assert visit.reload.active?

    # Back on the place page: nothing ticked, and how many the mission needs before going out
    get place_path(@cafe)
    assert_select "[data-phrase-picker-kept-value='[]']"
    assert_select "[data-phrase-picker-target=status]", text: "Choose 3 more before you go."
  end

  test "with fewer than 3 phrases the mission page can't start listening, and says how many to add" do
    visit = start_mission
    visit.change_mission_phrases!([place_phrases(:cafe_order).id, @card.id])

    get mission_visit_path(visit)
    assert_select ".mission-phrases-title", text: "Your phrases"
    assert_select ".mission-phrases-needed", text: /Add 1 more phrase to start\./ do
      assert_select "a[href='#{place_path(@cafe)}']", text: "Choose phrases"
    end
    assert_select "form[action='#{ready_visit_path(visit)}'] button[disabled]", text: "I'm here: start listening"

    patch ready_visit_path(visit) # e.g. from another tab, or the practice page's "I'm ready!"
    assert_redirected_to mission_visit_path(visit)
    assert_match(/at least 3 phrases/, flash[:alert])
    assert visit.reload.active?

    visit.change_mission_phrases!([place_phrases(:cafe_order), @for_here, @card].map(&:id))
    get mission_visit_path(visit)
    assert_select ".mission-phrases-needed", 0
    assert_select "form[action='#{ready_visit_path(visit)}'] button:not([disabled])", text: "I'm here: start listening"
  end

  test "with no phrases chosen the mission page says so" do
    visit = start_mission
    visit.change_mission_phrases!([])

    get mission_visit_path(visit)
    assert_select ".mission-sheet .place-phrases", text: /No phrases chosen yet/
    assert_select ".mission-phrases-needed", text: /Add 3 more phrases to start/
  end

  test "once out listening, the mission's place page can't change its phrases" do
    visit = start_mission([place_phrases(:cafe_order), @for_here, @card].map(&:id))
    visit.ready!

    get place_path(@cafe)
    assert_select "form#choose-place", 0
    assert_select "[data-controller=phrase-picker]", 0

    ids = [place_phrases(:cafe_greeting), place_phrases(:cafe_order), @for_here].map(&:id)
    patch visit_mission_phrases_path(visit), as: :turbo_stream, params: { place_phrase_ids: ids }
    assert_response :conflict # the page reloads, showing the phrases locked
    assert_no_enqueued_jobs only: [MissionTitleJob, PracticeMessageJob]
    assert_equal %w[ラテをください 店内でお召し上がりですか？ カードで払えますか？], visit.mission_phrases.map(&:japanese)
  end

  test "another user's mission's phrases can't be changed" do
    other = visits(:other_users_visit)
    other.active!
    patch visit_mission_phrases_path(other), params: { place_phrase_ids: [] }
    assert_response :not_found
  end

  # --- The user's own added phrases ---

  test "with no mission, the user's added phrases here can be ticked too" do
    sign_in users(:traveller)
    get place_path(@cafe)

    assert_select ".choose-hint", text: "You added these phrases."
    assert_select ".my-phrases input[type=checkbox][name='phrase_ids[]'][form=choose-place][disabled]", 3
    assert_select "input#keep_phrase_#{phrases(:earlier_cafe_phrase).id} + label .japanese", text: "レシートをください"
    # Each has the × to remove it, back to this page; starter phrases don't
    assert_select ".my-phrases .remove-phrase-btn[aria-label='Remove this phrase']", 3
    assert_select ".my-phrases form[action='#{phrase_path(phrases(:earlier_cafe_phrase), from: 'place')}']" \
                  "[data-turbo-confirm] button.remove-phrase-btn"
    assert_select "#place-phrases .remove-phrase-btn", 0
  end

  test "a phrase the user added that's also a starter phrase: both checkboxes share a key, to tick as one" do
    sign_in users(:traveller)
    own = visits(:cafe_earlier).phrases.create!(source: :heard, speaker: :staff, japanese: "いらっしゃいませ")

    get place_path(@cafe)

    assert_select "input[type=checkbox][data-phrase-key='いらっしゃいませ']", 2
    assert_select ".my-phrases input#keep_phrase_#{own.id}[data-phrase-key='いらっしゃいませ']"
    assert_select "#place-phrases input#keep_place_phrase_#{place_phrases(:cafe_greeting).id}" \
                  "[data-phrase-key='いらっしゃいませ']"
  end

  test "choosing the user's own phrases starts the mission with copies of them, counted towards the 3" do
    traveller = users(:traveller)
    sign_in traveller
    own_ids = [phrases(:earlier_cafe_phrase), phrases(:heard_phrase)].map(&:id)

    post place_visits_path(@cafe), params: { place_phrase_ids: [@card.id], phrase_ids: own_ids }

    visit = traveller.current_mission
    assert_redirected_to place_path(@cafe)
    picks = visit.mission_phrases.map(&:japanese)
    assert_equal "カードで払えますか？", picks.first # starter phrases first, then the user's own
    assert_equal %w[レシートをください 袋はご利用ですか？].sort, picks.drop(1).sort
    assert visit.mission_phrases.all?(&:prepped?)

    follow_redirect!
    # Ticked again on the place page, and listed once (the mission's copies aren't the user's added phrases)
    assert_select "[data-phrase-picker-kept-value='#{[@card.id].to_json}']" \
                  "[data-phrase-picker-kept-own-value='#{own_ids.sort.to_json}']"
    assert_select ".my-phrases .phrase-card", 3
    assert_select "[data-phrase-picker-target=status]", text: ""
  end

  test "fewer than 3 across both lists is turned away" do
    sign_in users(:traveller)
    assert_no_difference -> { Visit.count } do
      post place_visits_path(@cafe), params: { place_phrase_ids: [@card.id],
                                               phrase_ids: [phrases(:earlier_cafe_phrase).id] }
    end
    assert_match(/at least 3/, flash[:alert])
  end

  test "tapping saves the user's own ticked phrases too, and never another user's" do
    traveller = users(:traveller)
    sign_in traveller
    visit = traveller.start_mission!(@cafe, [place_phrases(:cafe_order), @for_here, @card].map(&:id))
    theirs = users(:other_traveller).visits.create!(place: @cafe)
                                    .phrases.create!(source: :heard, speaker: :staff, japanese: "お箸はいりますか？")

    patch visit_mission_phrases_path(visit), as: :turbo_stream,
          params: { place_phrase_ids: [@card.id], phrase_ids: [phrases(:heard_phrase).id, theirs.id] }

    assert_response :success
    assert_equal %w[カードで払えますか？ 袋はご利用ですか？], visit.mission_phrases.map(&:japanese)

    get place_path(@cafe)
    assert_select "[data-phrase-picker-kept-own-value='#{[phrases(:heard_phrase).id].to_json}']"
    assert_select "[data-phrase-picker-target=status]", text: "Choose 1 more before you go."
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
    assert_select ".mission-phrases-head a[href='#{place_path(@cafe)}']", text: "Change"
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
    assert_select ".listening[data-controller=recorder] button.record-btn"
    assert_select "form[action='#{complete_visit_path(visit)}'] button", text: "Finish without recording"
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
    assert_select "#mission-bar .mission-bar-top[data-action]", 0 # already on the review: the top doesn't open it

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
