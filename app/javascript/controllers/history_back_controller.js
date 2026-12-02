import { Controller } from "@hotwired/stimulus"

// A close link that goes back a page when there's one to go back to (closing the mission page
// returns wherever it was opened from); otherwise the link's own href.
export default class extends Controller {
  back(event) {
    if (window.history.length <= 1) return

    event.preventDefault()
    window.history.back()
  }
}
