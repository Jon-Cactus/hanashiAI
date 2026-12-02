puts "Cleaning database..."
# Children first, so foreign keys never block a delete
Message.destroy_all
UsedPhrase.destroy_all
Phrase.destroy_all
Visit.destroy_all
Place.destroy_all
User.destroy_all

# ===== Users =====
puts "Creating users..."

user_annie = User.create!(
  email: "annie@rails.com",
  password: "123123"
)

user_paul = User.create!(
  email: "paul@rails.com",
  password: "123123"
)

user_jon = User.create!(
  email: "jon@rails.com",
  password: "123123"
)

user_yoshi = User.create!(
  email: "yoshi@rails.com",
  password: "123123"
)

puts "Created #{User.count} user(s)."

# ===== Places =====
require "httparty"
require "json"

puts "Fetching places from Google Places API (New)..."

API_KEY = ENV.fetch("GOOGLE_API_BROWSER_KEY")

AREAS = ["Meguro", "Shibuya", "Ikebukuro"]

SEARCHES = {
  "cafe" => "cafes",
  "combini" => "convenience stores",
  "ramen" => "ramen"
}

FIELD_MASK = %w[
  places.id
  places.displayName
  places.formattedAddress
  places.location
  places.primaryType
  places.editorialSummary
  places.photos
].join(",")

def search_places(query)
  response = HTTParty.post(
    "https://places.googleapis.com/v1/places:searchText",
    headers: {
      "Content-Type" => "application/json",
      "X-Goog-Api-Key" => API_KEY,
      "X-Goog-FieldMask" => FIELD_MASK
    },
    body: {
      textQuery: query,
      languageCode: "en",
      regionCode: "JP",
      pageSize: 5
    }.to_json
  )

  raise "Places API error: #{response.dig('error', 'message')}" unless response.success?

  response.fetch("places", [])
end

def photo_url_for(place)
  photo = place["photos"]&.first
  return nil unless photo

  response = HTTParty.get(
    "https://places.googleapis.com/v1/#{photo['name']}/media",
    query: { maxWidthPx: 800, skipHttpRedirect: true, key: API_KEY }
  )

  unless response.success?
    puts "photo failed: #{response.code}"
    return nil
  end

  response["photoUri"]
end

AREAS.each do |area|
  SEARCHES.each do |category, search_term|
    query = "#{search_term} in #{area}, Tokyo"
    puts "Searching: #{query}"

    search_places(query).each do |result|
      name = result.dig("displayName", "text")

      # find_or_initialize_by means a place found by two searches
      # (e.g. on the Meguro/Shibuya border) is only saved once
      place = Place.find_or_initialize_by(google_place_id: result["id"])
      place.assign_attributes(
        name: name,
        description: result.dig("editorialSummary", "text") || "#{name} is a #{category} in #{area}, Tokyo.",
        lat: result.dig("location", "latitude"),
        long: result.dig("location", "longitude"),
        address: result["formattedAddress"],
        category: category,
        image_url: place.image_url || photo_url_for(result)
      )

      if place.save
        puts "  ✅ #{place.name}"
      else
        puts "  ❌ #{name}: #{place.errors.full_messages.join(', ')}"
      end
    end
  end
end

puts "Created #{Place.count} place(s)."

# ===== Visits =====
puts "Creating visits..."

# Coffee shops
visit_glitch = Visit.create!(
  user: user_annie,
  place: Place.where(category:"cafe").sample,
  rating: :great,
  status: "completed",
  prep: { goal: "Practiced ordering pour-over coffee in Japanese" }
)

visit_blue_bottle = Visit.create!(
  user: user_paul,
  place: Place.where(category:"cafe").sample,
  rating: :great,
  status: "completed",
  prep: { goal: "Learned how to order a matcha latte and an iced coffee" }
)

visit_fuglen = Visit.create!(
  user: user_jon,
  place: Place.where(category:"cafe").sample,
  status: "ready",
  prep: { goal: "Studied coffee-related vocabulary" }
)

# Restaurants
visit_ichiran = Visit.create!(
  user: user_yoshi,
  place: Place.where(category:"ramen").sample,
  rating: :great,
  status: "completed",
  prep: { goal: "Practiced ordering ramen and customizing toppings" }
)

visit_afuri = Visit.create!(
  user: user_annie,
  place: Place.where(category:"ramen").sample,
  status: "active",
  prep: { goal: "Need to learn how to order yuzu ramen" }
)

# Convenience stores
visit_familymart = Visit.create!(
  user: user_paul,
  place: Place.where(category:"combini").sample,
  rating: :okay,
  status: "completed",
  prep: { goal: "Practiced paying in cash and simple checkout phrases" }
)

visit_lawson = Visit.create!(
  user: user_jon,
  place: Place.where(category:"combini").sample,
  rating: :great,
  status: "completed",
  prep: { goal: "Learned how to ask for the total and pay by card" }
)

puts "Created #{Visit.count} visit(s)."

# ===== Phrases =====
puts "Creating phrases..."

# Glitch: pour-over
Phrase.create!(
  visit: visit_glitch,
  english: "Pour-over, please",
  japanese: "ハンドドリップでお願いします",
  romaji: "Hando dorippu de onegaishimasu"
)

Phrase.create!(
  visit: visit_glitch,
  english: "Which beans do you recommend?",
  japanese: "おすすめの豆はどれですか？",
  romaji: "Osusume no mame wa dore desu ka?"
)

# Blue Bottle: matcha latte + iced coffee
Phrase.create!(
  visit: visit_blue_bottle,
  english: "One matcha latte, please",
  japanese: "抹茶ラテを一つお願いします",
  romaji: "Matcha rate o hitotsu onegaishimasu"
)

Phrase.create!(
  visit: visit_blue_bottle,
  english: "Can I get an iced coffee?",
  japanese: "アイスコーヒーをいただけますか？",
  romaji: "Aisu koohii o itadakemasu ka?"
)

# Fuglen: coffee vocabulary
Phrase.create!(
  visit: visit_fuglen,
  english: "Hot, please",
  japanese: "ホットでお願いします",
  romaji: "Hotto de onegaishimasu"
)

# Ichiran: ordering + toppings
Phrase.create!(
  visit: visit_ichiran,
  english: "I'd like the ramen, please",
  japanese: "ラーメンをお願いします",
  romaji: "Raamen o onegaishimasu"
)

Phrase.create!(
  visit: visit_ichiran,
  english: "With extra chashu, please",
  japanese: "チャーシュー多めでお願いします",
  romaji: "Chaashuu oome de onegaishimasu"
)

# Afuri: yuzu ramen (planned)
Phrase.create!(
  visit: visit_afuri,
  english: "Yuzu-salt ramen, please",
  japanese: "柚子塩らーめんをお願いします",
  romaji: "Yuzu shio raamen o onegaishimasu"
)

Phrase.create!(
  visit: visit_afuri,
  english: "This one, please",
  japanese: "これをお願いします",
  romaji: "Kore o onegaishimasu"
)

# FamilyMart: paying cash + checkout
Phrase.create!(
  visit: visit_familymart,
  english: "Cash, please",
  japanese: "現金でお願いします",
  romaji: "Genkin de onegaishimasu"
)

Phrase.create!(
  visit: visit_familymart,
  english: "I don't need a bag",
  japanese: "袋はいりません",
  romaji: "Fukuro wa irimasen"
)

Phrase.create!(
  visit: visit_familymart,
  english: "Please heat it up",
  japanese: "温めてください",
  romaji: "Atatamete kudasai"
)

# Lawson: asking the total + paying by card
Phrase.create!(
  visit: visit_lawson,
  english: "How much is it?",
  japanese: "いくらですか？",
  romaji: "Ikura desu ka?"
)

Phrase.create!(
  visit: visit_lawson,
  english: "Can I pay by card?",
  japanese: "カードで払えますか？",
  romaji: "Kaado de haraemasu ka?"
)

Phrase.create!(
  visit: visit_lawson,
  english: "Thank you (after paying)",
  japanese: "ありがとうございました",
  romaji: "Arigatou gozaimashita"
)

# Phrases Jon heard staff say at Lawson and added on the review: his study list
[
  { english: "Would you like a bag?", japanese: "袋はご利用ですか？", romaji: "Fukuro wa goriyou desu ka?" },
  { english: "Shall I heat it up?", japanese: "温めますか？", romaji: "Atatamemasu ka?" },
  { english: "Do you have a point card?", japanese: "ポイントカードはお持ちですか？", romaji: "Pointo kaado wa omochi desu ka?" }
].each { |attrs| Phrase.create!(visit: visit_lawson, source: :heard, speaker: :staff, **attrs) }

puts "Created #{Phrase.count} phrase(s)."

# ===== Reviews =====
# Completed visits were already reviewed: put them in the history (reviewed_at, a few days apart)
# and record their prepped phrases as used.
puts "Adding review data to completed visits..."
Visit.completed.order(:id).each_with_index do |visit, index|
  visit.phrases.prepped.each do |phrase|
    visit.used_phrases.create!(phrase.slice(:japanese, :romaji, :english, :speaker))
  end
  visit.update!(reviewed_at: (index + 1).days.ago)
end

# The AI's feedback on the Lawson visit, as VisitFeedbackJob would write it (no recording, so it
# looks at the practice): shown in the visit history without calling the AI
visit_lawson.update!(
  feedback_status: :ready,
  feedback: {
    "summary" => "You practised the whole checkout well, but without a recording I couldn't hear the real one.",
    "went_well" => ["You practised the whole checkout, from the greeting to paying"],
    "to_improve" => ["When staff ask about a bag, try 袋は大丈夫です (Fukuro wa daijoubu desu): no bag, thanks"],
    "conversation" => [],
    "study_phrases" => [
      { "japanese" => "お箸はお付けしますか？", "romaji" => "Ohashi wa otsuke shimasu ka?",
        "english" => "Would you like chopsticks?" },
      { "japanese" => "レシートはご利用ですか？", "romaji" => "Reshiito wa goriyou desu ka?",
        "english" => "Do you need the receipt?" }
    ]
  }
)

puts "Done!"
