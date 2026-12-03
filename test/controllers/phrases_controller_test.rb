require "test_helper"

class PhrasesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveJob::TestHelper

  setup do
    @user = users(:traveller)
    @visit = visits(:konbini_ready)
    sign_in @user
  end

  def add_params(visit: @visit, place: nil, **overrides)
    { visit_id: visit&.id, place_id: place&.id,
      phrase: { japanese: "温めますか？", romaji: "Atatamemasu ka?", english: "Shall I heat it up?",
                speaker: "staff" }.merge(overrides) }.compact
  end

  test "the study button on a visit's phrase puts it on the study list, from that visit" do
    assert_difference "@visit.phrases.saved.count", 1 do
      post phrases_path, params: add_params
    end
    phrase = @visit.phrases.last
    assert_includes @user.study_phrases, phrase
    assert phrase.staff?
    assert_equal places(:konbini), phrase.place
    assert_redirected_to visit_path(@visit)
  end

  test "the study button on a starter phrase puts it on the study list with just its place, before any visit" do
    starter = place_phrases(:cafe_order)
    assert_difference "@user.study_phrases.count", 1 do
      post phrases_path, params: add_params(visit: nil, place: places(:cafe), japanese: starter.japanese,
                                            romaji: starter.romaji, english: starter.english, speaker: "customer")
    end
    phrase = @user.phrases.order(:id).last
    assert_nil phrase.visit
    assert_equal places(:cafe), phrase.place
    assert phrase.customer?
    assert phrase.saved?
    assert_includes @user.study_phrases_at(places(:cafe)), phrase
  end

  test "Turbo requests flip every study button for that phrase on the page" do
    post phrases_path, params: add_params, as: :turbo_stream
    assert_response :success
    key = ApplicationController.helpers.study_key("温めますか？")
    assert_match %(action="update" targets=".#{key}"), response.body
    assert_match "On your study list", response.body
  end

  test "a phrase already on the study list, from any visit or place, isn't added again" do
    post phrases_path, params: add_params
    assert_no_difference("Phrase.count") do
      post phrases_path, params: add_params(visit: visits(:cafe_ready))
      post phrases_path, params: add_params(visit: nil, place: places(:cafe))
    end
  end

  test "one of the visit's chosen phrases can still go on the study list (a mission's copies aren't on it)" do
    chosen = phrases(:konbini_phrase_0)
    chosen.update!(source: :prepped)

    assert_difference "@visit.phrases.saved.count", 1 do
      post phrases_path, params: add_params(japanese: chosen.japanese)
    end
    assert_includes @user.study_phrases.pluck(:japanese), chosen.japanese
  end

  test "a line without its romaji (or English) is added with what it has, and the AI fills in the rest after" do
    assert_enqueued_with(job: PhraseTranslationJob) do
      post phrases_path, params: add_params(romaji: "", english: "Shall I heat it up?")
    end
    phrase = @visit.phrases.last
    assert_nil phrase.romaji
    assert_equal "Shall I heat it up?", phrase.english
  end

  test "a complete phrase doesn't ask the AI" do
    assert_no_enqueued_jobs(only: PhraseTranslationJob) { post phrases_path, params: add_params }
  end

  test "a speaker that isn't one of Phrase's is a staff line" do
    post phrases_path, params: add_params(speaker: "manager")
    assert @visit.phrases.last.staff?
  end

  test "a phrase that can't be saved says why at the top of the page" do
    assert_no_difference "Phrase.count" do
      post phrases_path, params: add_params(japanese: "", romaji: "", english: ""), as: :turbo_stream
    end
    assert_response :unprocessable_entity
    assert_match 'action="update" target="flashes"', response.body
    assert_match "Please enter the phrase", response.body
  end

  test "phrases can't be added to another user's visit" do
    assert_no_difference "Phrase.count" do
      post phrases_path, params: add_params(visit: visits(:other_users_visit))
    end
    assert_response :not_found
  end

  test "editing a phrase fixes its text and returns to the visit" do
    phrase = phrases(:heard_phrase)
    get edit_phrase_path(phrase)
    assert_response :success
    assert_select "form[action='#{phrase_path(phrase)}'] input[name='phrase[english]'][value='Would you like a bag?']"

    patch phrase_path(phrase), params: { phrase: { japanese: "袋は要りますか？", romaji: " Fukuro wa irimasu ka? ",
                                                   english: "Do you need a bag?" } }
    assert_redirected_to visit_path(phrase.visit)
    phrase.reload
    assert_equal "袋は要りますか？", phrase.japanese
    assert_equal "Fukuro wa irimasu ka?", phrase.romaji
  end

  test "editing from a flashcard returns to the study page" do
    phrase = phrases(:heard_phrase)
    get edit_phrase_path(phrase, from: "study")
    assert_select "form[action='#{phrase_path(phrase, from: 'study')}']"
    patch phrase_path(phrase, from: "study"), params: { phrase: { japanese: "袋？", romaji: "", english: "" } }
    assert_redirected_to study_path
  end

  test "the return path ignores anything but study" do
    patch phrase_path(phrases(:heard_phrase), from: "https://evil.example"), params: { phrase: { english: "Bag?" } }
    assert_redirected_to visit_path(visits(:cafe_ready))
  end

  test "an edit that empties every field shows the form again" do
    phrase = phrases(:heard_phrase)
    patch phrase_path(phrase), params: { phrase: { japanese: "", romaji: " ", english: "" } }
    assert_response :unprocessable_entity
    assert_select ".text-danger", text: /Please enter the phrase/
    assert_equal "袋はご利用ですか？", phrase.reload.japanese
  end

  test "removing a phrase deletes it, taking it off the study list" do
    phrase = phrases(:heard_phrase)
    assert_difference("@user.study_phrases.count", -1) { delete phrase_path(phrase) }
    assert_redirected_to visit_path(phrase.visit)
    assert_not Phrase.exists?(phrase.id)
  end

  test "removing a phrase from the mission page goes back to the mission page" do
    phrase = phrases(:heard_phrase)
    delete phrase_path(phrase, from: "mission")
    assert_redirected_to mission_visit_path(phrase.visit)
    assert_not Phrase.exists?(phrase.id)
  end

  test "removing a phrase from the place page goes back to the place page" do
    phrase = phrases(:heard_phrase)
    delete phrase_path(phrase, from: "place")
    assert_redirected_to place_path(phrase.place)
    assert_not Phrase.exists?(phrase.id)
  end

  test "a phrase added on the place page, without a visit, goes back to the place page" do
    phrase = @user.add_to_study_list(japanese: "いらっしゃいませ", english: "Welcome", place: places(:cafe))
    get edit_phrase_path(phrase)
    assert_select ".page-subtitle", text: "From Test Cafe."
    patch phrase_path(phrase), params: { phrase: { english: "Welcome!" } }
    assert_redirected_to place_path(places(:cafe))
    delete phrase_path(phrase, from: "mission")
    assert_redirected_to place_path(places(:cafe))
  end

  test "other users' phrases can't be edited" do
    other = visits(:other_users_visit).phrases.create!(source: :heard, japanese: "他人")
    get edit_phrase_path(other)
    assert_response :not_found
  end

  test "other users' phrases can't be removed" do
    other = visits(:other_users_visit).phrases.create!(source: :heard, japanese: "他人")
    delete phrase_path(other)
    assert_response :not_found
    assert Phrase.exists?(other.id)
  end
end
