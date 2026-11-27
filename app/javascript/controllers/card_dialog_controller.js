import { Controller } from "@hotwired/stimulus"

// Carte de visite de l'accueil : ouvre le <dialog> qui porte le QR code. Un appui en dehors de
// la carte la referme — au milieu d'une conversation, on ne cherche pas un bouton.
export default class extends Controller {
  static targets = ["dialog"]

  // « /#carte » ouvre la carte d'emblée : c'est l'adresse à poser en raccourci sur l'écran
  // d'accueil du téléphone, pour ne pas chercher le bouton au milieu d'une conversation.
  connect() {
    if (window.location.hash === "#carte") this.open()
  }

  open() {
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  // Le voile fait partie du <dialog> : un clic dont la cible est le dialog lui-même est tombé
  // à côté de son contenu.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
