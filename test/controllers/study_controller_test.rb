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
    assert_select ".card-actions[hidden] .grade-buttons form[action='#{study_card_path(card)}']", 4
    assert_select ".flashcard-front .play-btn[data-tts-text-value='#{card.japanese}']" \
                  "[data-action='click->tts#play:stop keydown.enter->tts#play:stop']"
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

  test "listen mode: audio and place on the front, Japanese, romaji and English on the back" do
    card = phrases(:earlier_cafe_phrase)
    card.update!(due_at: 1.day.ago)
    get study_path(mode: "listen")

    assert_select ".flashcard.flashcard-listen"
    assert_select ".flashcard-front .play-btn[data-tts-text-value='#{card.japanese}']"
    assert_select ".flashcard-front .japanese", 0
    assert_select ".flashcard-front .flashcard-place", text: /Test Cafe/
    assert_select ".flashcard-back .japanese", text: card.japanese
    assert_select ".flashcard-back .romaji", text: card.romaji
    assert_select ".flashcard-back .english", text: card.english
    assert_select ".study-modes a.active[href='#{study_path(mode: 'listen')}']"
    assert_select ".grade-form input[name=mode][value=listen]", 4
  end

  test "grading in listen mode stays in listen mode, sharing the one schedule" do
    card = phrases(:heard_phrase)
    patch study_card_path(card), params: { grade: "easy", mode: "listen" }
    assert_redirected_to study_path(mode: "listen")
    assert_equal 4, card.reload.interval_days
  end

  test "a card without Japanese has nothing to play, so listen mode shows it as a read card" do
    @user.study_phrases.each { |phrase| phrase.update!(due_at: 1.day.from_now) }
    visits(:cafe_ready).phrases.create!(source: :heard, romaji: "Nanika", english: "Something")
    get study_path(mode: "listen")
    assert_select ".flashcard-listen", 0
    assert_select ".flashcard-front .romaji", text: "Nanika"
  end

  test "an unknown mode falls back to read" do
    get study_path(mode: "<script>")
    assert_select ".study-modes a.active[href='#{study_path}']"
  end

  test "the flipped card links to editing the phrase, returning to study" do
    phrases(:earlier_cafe_phrase).update!(due_at: 1.day.ago)
    get study_path
    assert_select ".card-actions a[href='#{edit_phrase_path(phrases(:earlier_cafe_phrase), from: 'study')}']"
  end
end

class PlaceStudyTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = users(:traveller)
    @place = places(:cafe)
    sign_in @user
    # Not due: the place drill shows them anyway
    @user.study_phrases.each { |phrase| phrase.update!(due_at: 3.days.from_now) }
    phrases(:earlier_cafe_phrase).update!(created_at: 3.days.ago) # added on the earlier visit
  end

  test "the place page links to the drill with the number of cards" do
    get place_path(@place)
    assert_select "a.practise-btn[href='#{study_place_path(@place)}']", text: /Practise these \(2 cards\)/
  end

  test "no drill link at a place with no study cards" do
    get place_path(places(:konbini))
    assert_select "a.practise-btn", 0
  end

  test "the drill shows every card from the place in order, with Next then Finish" do
    get study_place_path(@place)
    assert_response :success
    assert_select ".flashcard-front .japanese", text: phrases(:earlier_cafe_phrase).japanese # added first
    assert_select "p", text: "Card 1 of 2"
    assert_select ".card-actions[hidden] a[href='#{study_place_path(@place, card: 1, mode: 'read')}']", text: "Next"
    assert_select ".grade-buttons", 0

    get study_place_path(@place, card: 1, mode: "listen")
    assert_select ".flashcard-listen .play-btn[data-tts-text-value='#{phrases(:heard_phrase).japanese}']"
    assert_select ".card-actions a[href='#{place_path(@place)}']", text: "Finish"
  end

  test "the drill doesn't change the schedule" do
    assert_no_changes -> { @user.study_phrases.pluck(:due_at, :interval_days) } do
      get study_place_path(@place)
      get study_place_path(@place, card: 1)
    end
  end

  test "an out-of-range card number shows the nearest card" do
    get study_place_path(@place, card: 99)
    assert_select "p", text: "Card 2 of 2"
    get study_place_path(@place, card: "abc")
    assert_select "p", text: "Card 1 of 2"
  end

  test "the drill only has the user's cards from this place" do
    visits(:other_users_visit).phrases.create!(source: :heard, japanese: "他人")
    sign_in users(:other_traveller)
    get study_place_path(@place)
    assert_select ".flashcard", 0
    assert_select "p", text: /No study phrases from here yet/
  end
end
