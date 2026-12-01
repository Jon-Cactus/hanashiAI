import { Controller } from "@hotwired/stimulus"

// Study pages: tapping the card (or Enter / Space) flips it and reveals the actions under it
export default class extends Controller {
  static targets = ["card", "actions"]

  flip(event) {
    if (event.type === "keydown") event.preventDefault() // Space would scroll the page
    const flipped = this.cardTarget.classList.toggle("flipped")
    if (flipped) this.actionsTarget.hidden = false
  }
}
