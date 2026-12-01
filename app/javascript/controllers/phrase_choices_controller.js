import { Controller } from "@hotwired/stimulus"

// "Which phrases did you use?" on the review page: tapping a card ticks its checkbox
// without the list jumping. Left to the browser, a label click focuses the (visually
// hidden) checkbox and scrolls the list to bring it into view. Keyboard use is unchanged:
// tabbing to a checkbox still scrolls to it and Space still ticks it.
export default class extends Controller {
  toggle(event) {
    const label = event.target.closest("label[for]")
    if (!label) return

    const checkbox = document.getElementById(label.htmlFor)
    if (!checkbox) return

    event.preventDefault() // stops the browser focusing (and scrolling to) the checkbox
    checkbox.checked = !checkbox.checked
    checkbox.dispatchEvent(new Event("change", { bubbles: true }))
    checkbox.focus({ preventScroll: true })
  }
}
