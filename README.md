# HanashiAI

<img src="app/assets/images/Hana-logo.png" alt="Hana, the HanashiAI mascot" width="160">

HanashiAI helps you practice Japanese for real conversations at real places. Pick a café, ramen shop or convenience store near you, rehearse with an AI conversation partner, then go and have the conversation for real.

App home: https://taolao-256f8c6d4b86.herokuapp.com

## How It Works

1. **Find a place.** Browse nearby places on a map, or search by area.
2. **Choose your phrases.** Each place comes with AI-written starter phrases in Japanese, romaji and English, with audio. Pick at least three to use on your visit.
3. **Get ready.** Practice with an AI playing the staff, in a chat built around the phrases you chose.
4. **Go and talk.** Record the conversation while you're there, or finish without recording.
5. **Get feedback.** See a transcript of the conversation, what went well, what to improve and which of your phrases you used.
6. **Keep studying.** Save any phrase to your study list and review it with spaced-repetition flashcards.

## Getting Started

You need Ruby 3.3.5 and PostgreSQL. The codebase uses the app's original name, Taolao, for things like the databases.

### Setup

Install gems
```
bundle install
```

### ENV Variables

Create a `.env` file
```
touch .env
```
Inside `.env`, set these variables:
```
OPENAI_API_KEY=your_openai_key
GEMINI_API_KEY=your_gemini_key
GOOGLE_API_BROWSER_KEY=your_google_maps_key
```

| Variable | Used for |
| --- | --- |
| `OPENAI_API_KEY` | Starter phrases, practice chat, transcription and feedback. If it isn't set, the app uses `API_KEY` instead. |
| `GEMINI_API_KEY` | Phrase audio (text-to-speech) |
| `GOOGLE_API_BROWSER_KEY` | The map, area search and seed data. Enable the Maps JavaScript API, Geocoding API and Places API (New) for this key. |

### DB Setup

```
rails db:create
rails db:migrate
rails db:seed
```

Seeding deletes any existing data, then fetches places in Meguro, Shibuya and Ikebukuro from Google, so `GOOGLE_API_BROWSER_KEY` must be set first. It also creates the test accounts listed in [`db/seeds.rb`](db/seeds.rb).

### Run a server

```
rails s
```

Open http://localhost:3000. The map only shows places within 1 km, so if you're not near one of the seeded areas, search for one, such as "Shibuya" or "meguro".

Background jobs run inside the server in development. They write each place's starter phrases, so these can take a little while to appear after seeding.

### Tests and checks

```
rails test    # run the tests
bin/rubocop   # lint
bin/ci        # lint, security checks and tests
```

## Built With

- [Rails 8.1](https://guides.rubyonrails.org/) - Back-end / Front-end
- [Hotwire](https://hotwired.dev/) (Turbo and Stimulus) - Front-end interactivity and live updates
- [PostgreSQL](https://www.postgresql.org/) - Database, background jobs, cache and WebSockets (through Solid Queue, Solid Cache and Solid Cable)
- [Bootstrap 5](https://getbootstrap.com/) - Styling
- [RubyLLM](https://rubyllm.com/) with [OpenAI](https://platform.openai.com/) - Chat, phrases, transcription and feedback
- [Gemini](https://ai.google.dev/) - Text-to-speech
- [Google Maps Platform](https://developers.google.com/maps) - Map, geocoding and place data
- [Heroku](https://heroku.com/) - Deployment

## Team Members

- [Jonathan Spence](https://github.com/Jon-Cactus)
- [Yoshikazu Takeo](https://github.com/yowshi12)
- [Annie Ha](https://github.com/annieha1010)
- [Paul Essing](https://github.com/eequu1)

## Contributing

Pull requests are welcome. For major changes, please open an issue first to discuss what you would like to change.
