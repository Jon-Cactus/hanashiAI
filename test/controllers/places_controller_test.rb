require "test_helper"

class PlacesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveJob::TestHelper

  setup { sign_in users(:traveller) }

  test "first view of a place starts generating phrases in the background and says so" do
    place = places(:konbini)

    assert_enqueued_with(job: PlacePhrasesJob, args: [place]) { get place_path(place) }

    assert_response :success
    assert_select "turbo-cable-stream-source"
    assert_select "#place-phrases .phrases-generating", text: /Generating phrases/
  end

  test "a place with phrases shows them grouped by stage, without starting a job" do
    assert_no_enqueued_jobs { get place_path(places(:cafe)) }

    assert_select "#place-phrases .phrase-stage", text: "Arriving"
    assert_select "#place-phrases .phrase-card.staff-line .japanese", text: "いらっしゃいませ"
    assert_select "#place-phrases .phrase-card .japanese", text: "ラテをください"
    assert_select ".phrases-generating", 0
  end

  test "every starter phrase has the study button, sent with just the place (no visit there yet)" do
    get place_path(places(:konbini)) # no starter phrases yet: nothing to add
    assert_select ".study-btn", 0

    get place_path(places(:cafe))
    button = "#place-phrases .phrase-card form.study-btn-form[action='#{phrases_path}']"
    assert_select "#{button} input[name=place_id][value='#{places(:cafe).id}']", 2
    assert_select "#{button} input[name=visit_id]", 0
    assert_select "#{button} input[name='phrase[speaker]'][value=staff]", 1 # いらっしゃいませ
  end

  test "a starter phrase already on the study list shows it's there" do
    users(:traveller).add_to_study_list(japanese: "いらっしゃいませ", place: places(:konbini)) # from anywhere
    get place_path(places(:cafe))
    assert_select "#place-phrases .study-btn.on-list", 1
    assert_select "#place-phrases .study-slot.#{ApplicationController.helpers.study_key('いらっしゃいませ')} .on-list"
  end
end

class PlacesControllerYourPhrasesTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test "the user's own phrases here are on the study list, and say so" do
    sign_in users(:traveller)
    get place_path(places(:cafe))
    assert_select ".my-phrases .phrase-card .study-btn.on-list", 3
  end

  test "the place page lists the user's own phrases from visits there" do
    sign_in users(:traveller)
    get place_path(places(:cafe))

    assert_select ".choose-hint", text: "You added these phrases."
    assert_select ".my-phrases .phrase-card.staff-line .japanese", text: "レシートをください"
    assert_select ".phrase-card .japanese", text: "ラテをください", count: 1 # already a key phrase
  end

  test "a phrase the user added that's also a starter phrase is listed in both, as the Practice count has it" do
    traveller = users(:traveller)
    visits(:cafe_earlier).phrases.create!(source: :heard, speaker: :staff, japanese: "いらっしゃいませ",
                                          romaji: "Irasshaimase", english: "Welcome!")
    sign_in traveller
    get place_path(places(:cafe))

    assert_select ".my-phrases .japanese", text: "いらっしゃいませ", count: 1
    assert_select "#place-phrases .japanese", text: "いらっしゃいませ", count: 1
    assert_select ".practise-btn", text: /Practice these \(#{traveller.study_phrases_at(places(:cafe)).count} cards\)/
    assert_select ".my-phrases .phrase-card", 4
  end

  test "a mission's kept copies aren't listed as the user's added phrases" do
    sign_in users(:traveller)
    get place_path(places(:cafe))

    assert_select ".my-phrases .phrase-card", 3 # heard and typed in, not prepped
    assert_select ".my-phrases .japanese", text: "ホットでお願いします", count: 0
  end

  test "other users don't see someone's phrases" do
    sign_in users(:other_traveller)
    get place_path(places(:cafe))

    assert_select ".my-phrases", count: 0
    assert_select ".japanese", text: "レシートをください", count: 0
  end
end
