import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// The listening page's record button.
// - First tap: records the conversation with the phone's microphone, keeping the screen awake.
// - Second tap: uploads the recording (urlValue: RecordingsController), which finishes the visit, then
//   opens the review, where the AI's feedback arrives.
// - A failed upload keeps the recording on the page for "Try again" (or "Discard recording").
// The page's data-state (idle / recording / saving / failed) picks which .when-<state> parts are shown.
export default class extends Controller {
  static targets = ["button", "timer", "error"]
  static values = {
    url: String,
    maxMinutes: { type: Number, default: 20 } // stops by itself then; OpenAI transcribes up to 25MB
  }

  // What MediaRecorder can make, best first (Safari only makes mp4), and the file extension to upload it with
  static formats = [
    ["audio/webm;codecs=opus", "webm"],
    ["audio/webm", "webm"],
    ["audio/mp4", "mp4"],
    ["audio/ogg;codecs=opus", "ogg"]
  ]

  connect() {
    if (!navigator.mediaDevices?.getUserMedia || !window.MediaRecorder) {
      this.buttonTarget.disabled = true
      this.showError("This browser can't record here. You can still finish without recording.")
    }
  }

  // Leaving mid-recording (after confirmLeave): let go of the microphone. The recording is lost.
  disconnect() {
    this.stopTimer()
    this.releaseMicrophone()
  }

  get state() {
    return this.element.dataset.state
  }

  set state(value) {
    this.element.dataset.state = value
  }

  // Something on this page that leaving would lose
  get busy() {
    return this.state === "recording" || Boolean(this.recording)
  }

  toggle() {
    if (this.state === "idle") this.start()
    else if (this.state === "recording") this.stop()
  }

  async start() {
    if (this.starting) return // a second tap while the browser asks for the microphone
    this.starting = true
    this.hideError()
    try {
      this.stream = await navigator.mediaDevices.getUserMedia({ audio: true })
    } catch (error) {
      this.showError(error.name === "NotAllowedError"
        ? "Allow this site to use the microphone to record, or finish without recording."
        : "Couldn't start the microphone. Try again, or finish without recording.")
      return
    } finally {
      this.starting = false
    }

    const [mimeType, extension] = this.constructor.formats.find(([type]) => MediaRecorder.isTypeSupported(type)) ||
                                  ["", "webm"]
    this.extension = extension
    this.chunks = []
    // 32 kbps is plenty for speech: 20 minutes stay well under the 25MB the transcription takes
    this.recorder = new MediaRecorder(this.stream, mimeType ? { mimeType, audioBitsPerSecond: 32000 } : {})
    this.recorder.addEventListener("dataavailable", (event) => {
      if (event.data.size > 0) this.chunks.push(event.data)
    })
    this.recorder.addEventListener("stop", () => this.recorded(), { once: true })
    this.recorder.addEventListener("error", () => this.stop(), { once: true })
    this.recorder.start(1000) // a chunk every second

    this.startedAt = Date.now()
    this.timer = setInterval(() => this.tick(), 1000)
    this.tick()
    this.state = "recording"
    this.keepAwake()
  }

  // The recorder's "stop" event then calls recorded()
  stop() {
    if (this.recorder && this.recorder.state !== "inactive") this.recorder.stop()
  }

  recorded() {
    this.stopTimer()
    this.releaseMicrophone()
    const recording = new Blob(this.chunks, { type: this.recorder.mimeType || "audio/webm" })
    this.chunks = []
    if (recording.size === 0) {
      this.state = "idle"
      this.showError("Nothing was recorded. Try again, or finish without recording.")
      return
    }

    this.recording = recording
    this.upload()
  }

  async upload() {
    if (!this.recording) return

    this.state = "saving"
    this.hideError()
    const body = new FormData()
    body.append("recording", this.recording, `conversation.${this.extension}`)
    try {
      const response = await fetch(this.urlValue, {
        method: "POST",
        body,
        headers: { "X-CSRF-Token": this.csrfToken, Accept: "application/json" }
      })
      const answer = await response.json().catch(() => ({}))
      if (!response.ok || !answer.location) throw new Error(answer.error || `status ${response.status}`)

      this.recording = null // saved: nothing left to lose by leaving
      Turbo.visit(answer.location)
    } catch (error) {
      console.error("Recording upload failed:", error)
      this.state = "failed"
    }
  }

  // "Discard recording" after a failed upload: back to the start, to record again or finish without
  discard() {
    if (!confirm("Discard your recording? You won't get feedback on the real conversation.")) return

    this.recording = null
    this.state = "idle"
  }

  // turbo:before-visit: a link away from the page mid-recording, or with an unsaved recording
  confirmLeave(event) {
    if (this.busy && !confirm("Leave this page? Your recording will be lost.")) event.preventDefault()
  }

  // beforeunload: the same when closing or reloading the tab
  warnUnload(event) {
    if (!this.busy) return

    event.preventDefault()
    event.returnValue = ""
  }

  // Keeps the screen on while recording: phones stop recording once the screen locks. The browser lets
  // go of the lock when the page is hidden, so it's asked for again when the page is back
  // (visibilitychange). Browsers without it: the screen may sleep.
  async keepAwake() {
    if (this.state !== "recording" || document.visibilityState !== "visible" || !navigator.wakeLock) return

    try {
      this.wakeLock = await navigator.wakeLock.request("screen")
    } catch {
      // not allowed (e.g. battery saver): the screen may sleep
    }
  }

  tick() {
    const seconds = Math.floor((Date.now() - this.startedAt) / 1000)
    this.timerTarget.textContent = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`
    if (seconds >= this.maxMinutesValue * 60) this.stop()
  }

  stopTimer() {
    clearInterval(this.timer)
    this.timer = null
  }

  releaseMicrophone() {
    this.stream?.getTracks().forEach((track) => track.stop())
    this.stream = null
    this.wakeLock?.release().catch(() => {})
    this.wakeLock = null
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.hidden = false
  }

  hideError() {
    this.errorTarget.hidden = true
  }

  get csrfToken() {
    return document.querySelector('meta[name="csrf-token"]')?.content
  }
}
