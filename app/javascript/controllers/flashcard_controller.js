import { Controller } from "@hotwired/stimulus"

// Study page: tapping the card flips it to the English side and reveals the grade buttons
export default class extends Controller {
  static targets = ["card", "grades"]

  flip() {
    const flipped = this.cardTarget.classList.toggle("flipped")
    if (flipped) this.gradesTarget.hidden = false
  }
}
