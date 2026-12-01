import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["all", "item"]

  selectAll() {
    if (this.allTarget.checked) {
      this.itemTargets.forEach(item => item.checked = false)
    }
    this.submit()
  }

  selectItem() {
    this.allTarget.checked = false

    const hasAnyChecked = this.itemTargets.some(item => item.checked)
    if (!hasAnyChecked) {
      this.allTarget.checked = true
    }

    this.submit()
  }

  submit() {
    this.element.closest("form")?.requestSubmit()
  }
}
