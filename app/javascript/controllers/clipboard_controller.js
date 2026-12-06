import { Controller } from "@hotwired/stimulus"

// Copies a piece of text to the clipboard of the browser in use, and says so
// on the control for a moment.
export default class extends Controller {
  static values = { text: String }
  static targets = ["label"]

  async copy() {
    const label = this.labelTarget.textContent

    try {
      await navigator.clipboard.writeText(this.textValue)
      this.labelTarget.textContent = "Copied"
    } catch {
      this.labelTarget.textContent = "Copy failed"
    }

    setTimeout(() => { this.labelTarget.textContent = label }, 1500)
  }
}
