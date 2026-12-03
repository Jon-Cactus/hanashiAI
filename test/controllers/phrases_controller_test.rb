require "test_helper"

class PhrasesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = users(:traveller)
    @visit = visits(:konbini_ready)
    sign_in @user
  end

  def add_params(index: 0, **overrides)
    { suggestion: index,
      phrase: { japanese: "温めますか？", romaji: "Atatamemasu ka?", english: "Shall I heat it up?" }.merge(overrides) }
  end

  test "adding a suggestion saves it as a heard phrase on the user's study list" do
    assert_difference "@visit.phrases.heard.count", 1 do
      post visit_phrases_path(@visit), params: add_params
    end
    assert_includes @user.study_phrases, @visit.phrases.last
    assert @visit.phrases.last.staff? # suggestions are things staff say
    assert_redirected_to review_visit_path(@visit)
  end

  test "works before the visit is reviewed" do
    assert_not @visit.reviewed?
    assert_difference("Phrase.count", 1) { post visit_phrases_path(@visit), params: add_params }
  end

  test "Turbo requests flip the suggestion to Added" do
    post visit_phrases_path(@visit), params: add_params(index: 3), as: :turbo_stream
    assert_response :success
    assert_match 'action="replace" target="suggestion_3"', response.body
    assert_match "Added", response.body
  end

  test "adding the same suggestion twice doesn't duplicate it" do
    post visit_phrases_path(@visit), params: add_params
    assert_no_difference("Phrase.count") { post visit_phrases_path(@visit), params: add_params }
  end

  test "one of the visit's chosen phrases can still go on the study list (the feedback suggests ones they struggled with)" do
    chosen = phrases(:konbini_phrase_0)
    chosen.update!(source: :prepped)

    assert_difference "@visit.phrases.heard.count", 1 do
      post visit_phrases_path(@visit), params: add_params(japanese: chosen.japanese)
    end
    assert_includes @user.study_phrases.pluck(:japanese), chosen.japanese
  end

  test "a suggestion without Japanese is rejected" do
    assert_no_difference "Phrase.count" do
      post visit_phrases_path(@visit), params: add_params(japanese: "", romaji: "", english: ""), as: :turbo_stream
    end
    assert_response :unprocessable_entity
  end

  test "phrases can't be added to another user's visit" do
    post visit_phrases_path(visits(:other_users_visit)), params: add_params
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
    assert_redirected_to place_path(phrase.visit.place)
    assert_not Phrase.exists?(phrase.id)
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
