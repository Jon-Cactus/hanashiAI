import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    // Remove the highlight card on DOM after 2.5s (2500ms)
    setTimeout(() => {
      this.element.remove()
    }, 2500)
  }
}
