import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// The starter phrases on the place page, tapped to tick them.
// - Choosing a place ("Choose this place" / "Swap to this place"): tick at least `min` of them, or none
//   and the server picks some. While 1 to min-1 are ticked, the button is disabled (the server checks too).
// - The mission's own place, while getting ready (`saveUrl`): no button. The mission's phrases (`kept`)
//   come ticked and every tap saves the ticked phrases to the mission at once, however many there are:
//   the mission needs `min` only to start listening, and the status line says how many more to choose.
// The phrase list is replaced by PlacePhrasesJob once it's generated, so each checkbox is enabled
// as it connects (they're rendered disabled for pages where nobody is choosing).
export default class extends Controller {
  static targets = ["checkbox", "submit", "count", "status"]
  static values = { min: Number, kept: Array, saveUrl: String }

  checkboxTargetConnected(checkbox) {
    checkbox.disabled = false
    if (this.keptValue.includes(Number(checkbox.value))) checkbox.checked = true
    this.update()
  }

  checkboxTargetDisconnected() {
    this.update()
  }

  // change on a phrase's checkbox
  change({ target }) {
    if (this.hasSaveUrlValue && this.checkboxTargets.includes(target)) this.save()
    this.update()
  }

  update() {
    const chosen = this.chosen().length
    const isNotEnough = chosen < this.minValue
    const tooFew = chosen > 0 && chosen < this.minValue

    this.checkboxTargets.forEach((checkbox) => {
      checkbox.closest(".phrase-pick")?.classList.toggle("kept", checkbox.checked)
    })

    if (this.hasSubmitTarget) {
      this.submitTarget.disabled = isNotEnough
      this.submitTarget.classList.toggle("inactive-btn", isNotEnough)
      this.submitTarget.classList.toggle("navy-btn", !isNotEnough)
    }

    this.countTargets.forEach((count) => { count.textContent = this.message(chosen, tooFew) })
  }

  message(chosen, tooFew) {
    if (chosen === 0) return `Choose ${this.minValue} or more phrases to keep, or none and we'll choose for you.`
    if (tooFew) return `${chosen} chosen: choose at least ${this.minValue}.`
    return `${chosen} phrases chosen.`
  }

  chosen() {
    return this.checkboxTargets.filter((checkbox) => checkbox.checked)
  }

  // One save at a time, each sending what's ticked by then, so taps in quick succession can't
  // reach the server out of order: the last one saved is always the latest
  save() {
    this.unsaved = true
    if (!this.saving) this.saveAll()
  }

  async saveAll() {
    this.saving = true
    this.showStatus("Saving…")
    try {
      while (this.unsaved) {
        this.unsaved = false
        await this.send()
      }
      this.showStatus(this.savedMessage())
    } catch {
      // Out listening already (another tab), signed out, offline…: show the page as it really is
      Turbo.visit(window.location.href, { action: "replace" })
    } finally {
      this.saving = false
    }
  }

  // The server answers with the mission bar, its line reset until the new phrases' line is written
  async send() {
    const body = new FormData()
    this.chosen().forEach((checkbox) => body.append("place_phrase_ids[]", checkbox.value))
    const response = await fetch(this.saveUrlValue, {
      method: "PATCH",
      body,
      headers: { Accept: "text/vnd.turbo-stream.html", "X-CSRF-Token": this.csrfToken() }
    })
    // A redirect means it wasn't saved (signed out: fetch follows it to the sign-in page)
    if (!response.ok || response.redirected) throw new Error(`Saving phrases failed: ${response.status}`)
    Turbo.renderStreamMessage(await response.text())
  }

  // Worded like the place page's first message ("Choose 2 more before you go.")
  savedMessage() {
    const needed = this.minValue - this.chosen().length
    return needed > 0 ? `Saved. Choose ${needed} more before you go.` : "Saved to your mission."
  }

  showStatus(text) {
    if (this.hasStatusTarget) this.statusTarget.textContent = text
  }

  csrfToken() {
    return document.querySelector("meta[name=csrf-token]")?.content
  }
}
