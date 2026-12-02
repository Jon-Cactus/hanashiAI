import { Controller } from "@hotwired/stimulus"

// Mic button: listens to what the user says and sends it as their message
export default class extends Controller {
  static targets = ["content", "langButton", "bar"]
  static values = { lang: { type: String, default: "ja-JP" } } // the language the mic listens for

  listen() {
    const SpeechRecognition = window.SpeechRecognition || window.webkitSpeechRecognition

    if (!SpeechRecognition) {
      alert("Sorry, this browser can't listen. Try Chrome or Safari.")
      return
    }

    if (this.recognition) { // already listening? then this click means "stop"
      this.recognition.stop()
      return
    }

    this.recognition = new SpeechRecognition()
    this.recognition.lang = this.langValue // the language picked with the toggle

    // The whole navy bar turns red while listening
    this.recognition.onstart = () => this.barTarget.classList.add("mic-on")
    this.recognition.onend = () => {
      this.barTarget.classList.remove("mic-on")
      this.recognition = null // finished: the next click can start a new one
    }
    this.recognition.onerror = (error) => console.log("Speech error:", error.error)

    this.recognition.onresult = (result) => {
      this.contentTarget.value = result.results[0][0].transcript
      this.element.requestSubmit()
    }

    this.recognition.start()
  }

  // Language toggle: remember the clicked language and highlight only that button
  choose(event) {
    this.langValue = event.params.lang
    this.langButtonTargets.forEach((button) => button.classList.remove("active"))
    event.currentTarget.classList.add("active")
  }
}
