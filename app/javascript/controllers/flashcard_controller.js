import { Controller } from "@hotwired/stimulus"

// Study pages: tapping the card (or Enter / Space) flips it. The face turned away is inert, so the
// ✗ / ✓ buttons on the back can't be pressed through the front. Taps on the card's own controls
// (the ⋮ menu, links, the grade buttons) don't flip it. The place drill's Next button sits under
// the card (the optional actions target) and appears on the first flip.
export default class extends Controller {
  static targets = ["card", "front", "back", "actions"]

  flip(event) {
    if (event.target.closest(".card-menu, form, a, button")) return
    if (event.type === "keydown") event.preventDefault() // Space would scroll the page

    const flipped = this.cardTarget.classList.toggle("flipped")
    this.frontTarget.inert = flipped
    this.backTarget.inert = !flipped
    if (flipped && this.hasActionsTarget) this.actionsTarget.hidden = false
  }
}
