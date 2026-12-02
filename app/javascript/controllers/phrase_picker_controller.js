import { Controller } from "@hotwired/stimulus"

// "Choose this place" on the place page: tick the starter phrases to keep for the mission, at
// least `min` of them, or none and the server picks some. While 1 to min-1 are ticked, the button
// is disabled and the hints say why (the server checks too).
// The phrase list is replaced by PlacePhrasesJob once it's generated, so each checkbox is enabled
// as it connects (they're rendered disabled for pages where nobody is choosing).
// On the mission's own place page, `kept` holds the phrases the mission already has: they come ticked.
export default class extends Controller {
  static targets = ["checkbox", "submit", "count"]
  static values = { min: Number, kept: Array }

  checkboxTargetConnected(checkbox) {
    checkbox.disabled = false
    if (this.keptValue.includes(Number(checkbox.value))) checkbox.checked = true
    this.update()
  }

  checkboxTargetDisconnected() {
    this.update()
  }

  update() {
    const chosen = this.checkboxTargets.filter((checkbox) => checkbox.checked).length
    const tooFew = chosen > 0 && chosen < this.minValue

    this.checkboxTargets.forEach((checkbox) => {
      checkbox.closest(".phrase-pick")?.classList.toggle("kept", checkbox.checked)
    })
    if (this.hasSubmitTarget) this.submitTarget.disabled = tooFew
    this.countTargets.forEach((count) => { count.textContent = this.message(chosen, tooFew) })
  }

  message(chosen, tooFew) {
    if (chosen === 0) return `Choose ${this.minValue} or more phrases to keep, or none and we'll choose for you.`
    if (tooFew) return `${chosen} chosen: choose at least ${this.minValue}.`
    return `${chosen} phrases chosen.`
  }
}
