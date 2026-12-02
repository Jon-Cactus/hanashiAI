import { Controller } from "@hotwired/stimulus"

// A visit's recording (visits/_recording). Browsers record webm without saying how long it is, so the
// player shows no length and can't seek. On loadedmetadata, seeking far past the end makes the browser
// read to the end and work the length out; then it's back to the start.
export default class extends Controller {
  fix() {
    const audio = this.element
    if (audio.duration !== Infinity) return

    audio.addEventListener("timeupdate", () => { audio.currentTime = 0 }, { once: true })
    audio.currentTime = Number.MAX_SAFE_INTEGER
  }
}
