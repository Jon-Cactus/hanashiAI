import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["track", "previous", "next"]

  connect() {
    if (!this.hasTrackTarget) return
    this.update()
  }

  get cards() {
    return Array.from(this.trackTarget.querySelectorAll(".place-card"))
  }

  get dots() {
    return Array.from(this.element.querySelectorAll(".slider-dot"))
  }

  previous() {
    this.goToIndex(this.activeIndex - 1)
  }

  next() {
    this.goToIndex(this.activeIndex + 1)
  }

  goTo(event) {
    const index = Number(event.currentTarget.dataset.index)
    this.goToIndex(index)
  }

  // A marker was tapped on the map (google-maps controller): scroll to its card
  show(event) {
    this.goToIndex(event.detail.index)
  }

  goToIndex(index) {
    const card = this.cards[index]
    if (!card) return

    const track = this.trackTarget
    const cardCenter = card.offsetLeft + card.offsetWidth / 2
    const targetScroll = cardCenter - track.clientWidth / 2

    track.scrollTo({
      left: targetScroll,
      behavior: "smooth"
    })
  }

  update() {
    if (!this.hasTrackTarget) return

    // Work out the centred card once per frame, not on every scroll event
    if (this.ticking) return
    this.ticking = true

    requestAnimationFrame(() => {
      const track = this.trackTarget
      const trackCenter = track.getBoundingClientRect().left + track.clientWidth / 2

      let closestIndex = 0
      let closestDistance = Infinity

      this.cards.forEach((card, index) => {
        const cardCenter = card.getBoundingClientRect().left + card.offsetWidth / 2
        const distance = Math.abs(trackCenter - cardCenter)

        if (distance < closestDistance) {
          closestDistance = distance
          closestIndex = index
        }
      })

      // Tell the map which card is showing, so it can highlight that marker
      if (this.activeIndex !== closestIndex) {
        this.dispatch("change", { detail: { index: closestIndex } })
      }
      this.activeIndex = closestIndex

      this.dots.forEach((dot, index) => {
        dot.classList.toggle("active", index === closestIndex)
      })

      if (this.hasPreviousTarget) {
        this.previousTarget.disabled = closestIndex === 0
      }
      if (this.hasNextTarget) {
        this.nextTarget.disabled = closestIndex === this.cards.length - 1
      }

      this.ticking = false
    })
  }
}
