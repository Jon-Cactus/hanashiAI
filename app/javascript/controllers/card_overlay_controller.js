import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  toggle(event) {
    if (event.target.closest('a') || event.target.closest('button')) {
      return
    }

    // Toggle active state for mobile / touch screens
    this.element.classList.toggle("active")
  }
}
