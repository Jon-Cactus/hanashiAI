import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="chat-scroll"
export default class extends Controller {
  static targets = ["message"]

  messageTargetConnected() {
    this.element.scrollTo(0, this.element.scrollHeight)
  }
}
