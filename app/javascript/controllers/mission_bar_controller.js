import { Controller } from "@hotwired/stimulus"

// The mission bar, fixed to the bottom of the screen.
// - Keeps --mission-bar-height on the body at the bar's real height, so the page leaves that much
//   room at its end and nothing (e.g. the review chat's input) stays hidden under the bar.
// - Tapping the bar's top (the handle and the steps) follows the Open link.
// - On the mission's review page: once "Finish" has saved the review, the Feedback step is ticked
//   and held on screen for a moment; then the next page (the map, with the bar back to "No mission
//   yet") is shown. A review that didn't save (no rating) leaves the bar as it was.
export default class extends Controller {
  static targets = ["finish", "currentStep", "open"]
  static values = { hold: { type: Number, default: 800 } } // ms the ticked step stays on screen

  connect() {
    this.resizeObserver = new ResizeObserver(() => {
      document.body.style.setProperty("--mission-bar-height", `${this.element.offsetHeight}px`)
    })
    this.resizeObserver.observe(this.element)
  }

  disconnect() {
    this.resizeObserver?.disconnect()
  }

  // click on the bar's top: the same as tapping Open (a Turbo visit to the mission's page)
  open() {
    if (this.hasOpenTarget) this.openTarget.click()
  }

  // turbo:submit-end: fires after the review is saved (and the map page fetched), before it's shown
  finished({ detail: { formSubmission, success } }) {
    if (!success || !this.hasFinishTarget || formSubmission.submitter !== this.finishTarget) return

    if (this.hasCurrentStepTarget) {
      this.currentStepTarget.classList.replace("current", "done")
      this.currentStepTarget.removeAttribute("aria-current")
    }
    this.finishTarget.disabled = true
    this.finishedAt = Date.now()
  }

  // turbo:before-render: keeps the ticked bar on screen until the hold is over
  holdRender(event) {
    if (!this.finishedAt) return

    const wait = this.holdValue - (Date.now() - this.finishedAt)
    this.finishedAt = null
    if (wait <= 0) return

    event.preventDefault()
    setTimeout(() => event.detail.resume(), wait)
  }
}
