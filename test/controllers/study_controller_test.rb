require "test_helper"

class StudyControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = users(:traveller)
    sign_in @user
  end

  test "shows the next due card: Japanese, romaji and place on the front, English on the back" do
    card = phrases(:earlier_cafe_phrase)
    card.update!(due_at: 1.day.ago) # due longest: first
    get study_path

    assert_response :success
    assert_select ".flashcard-front .japanese", text: card.japanese
    assert_select ".flashcard-front .romaji", text: card.romaji
    assert_select ".flashcard-front .flashcard-place", text: /Test Cafe/
    assert_select ".flashcard-back .english", text: card.english
    assert_select ".grade-buttons[hidden] form[action='#{study_card_path(card)}']", 4
    assert_select ".grade-again .grade-interval", text: "10 min"
    assert_select ".grade-easy .grade-interval", text: "4 days"
  end

  test "the navbar links to the study page with the number of cards due" do
    get study_path
    assert_select "a.study-link[href='#{study_path}'] .badge", text: "2"
  end

  test "grading a card schedules it and shows the next one" do
    card = phrases(:heard_phrase)
    patch study_card_path(card), params: { grade: "good" }

    assert_redirected_to study_path
    assert_equal 1, card.reload.interval_days
    follow_redirect!
    assert_select ".flashcard-front .japanese", text: phrases(:earlier_cafe_phrase).japanese
  end

  test "with nothing due, says when the next card is due" do
    @user.study_phrases.each { |phrase| phrase.update!(due_at: 2.days.from_now) }
    get study_path
    assert_select ".study-done", text: /All done/
    assert_select ".flashcard", 0
    assert_select ".study-link .badge", 0
  end

  test "an empty study list explains how to add phrases" do
    sign_in users(:other_traveller)
    get study_path
    assert_select "p", text: /study list is empty/
  end

  test "an unknown grade is rejected" do
    patch study_card_path(phrases(:heard_phrase)), params: { grade: "perfect" }
    assert_response :unprocessable_entity
  end

  test "phrases that aren't heard can't be graded" do
    patch study_card_path(phrases(:manual_phrase)), params: { grade: "good" }
    assert_response :not_found
  end

  test "other users' phrases can't be graded" do
    other = visits(:other_users_visit).phrases.create!(source: :heard, japanese: "他人")
    patch study_card_path(other), params: { grade: "good" }
    assert_response :not_found
  end
end
