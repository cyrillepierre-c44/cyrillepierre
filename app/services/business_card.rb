require "rqrcode"

# La carte de visite que Cyrille tend en réseautant (27/11/2026) : sur téléphone, l'accueil
# affiche un bouton qui ouvre un QR code ; l'appareil photo de l'interlocuteur y lit une fiche
# de contact (vCard) et propose de l'enregistrer — sans réseau, sans application, sans passer
# par le site. Tout vient de `SiteIdentity` : la carte ne peut pas dire autre chose que le site.
#
# ⚠ Le QR contient la fiche elle-même, pas une adresse : chaque caractère ajouté resserre les
# carrés et le rend plus dur à lire sur un écran tendu à bout de bras. Pas de photo, pas de
# note, une seule ligne de titre. La même fiche est servie en fichier sur `/carte.vcf`.
module BusinessCard
  TITLE = "Manager industriel · Performance & Excellence opérationnelle".freeze
  FILENAME = "cyrille-pierre.vcf".freeze
  COLOR = "1a2332".freeze

  # vCard 3.0, la version que lisent à la fois l'appareil photo d'iOS et celui d'Android.
  def self.vcard
    first, last = SiteIdentity::NAME.split(" ", 2)
    ["BEGIN:VCARD", "VERSION:3.0", "N:#{last};#{first};;;", "FN:#{SiteIdentity::NAME}", "TITLE:#{TITLE}",
     "TEL;TYPE=CELL:#{SiteIdentity::PHONE_E164}", "EMAIL;TYPE=WORK:#{SiteIdentity::EMAIL}",
     "URL:#{SiteIdentity::HOST}", "ADR;TYPE=WORK:;;;Lyon;;;France", "END:VCARD"].join("\r\n")
  end

  # Sombre sur blanc, avec sa marge : un QR clair sur fond sombre n'est pas lu par tous les
  # téléphones. Le résultat ne dépend que de constantes, il n'est calculé qu'une fois.
  def self.qr_svg
    @qr_svg ||= RQRCode::QRCode.new(vcard, level: :m)
                               .as_svg(use_path: true, viewbox: true, module_size: 1, offset: 4,
                                       fill: "ffffff", color: COLOR, svg_attributes: { class: "card-qr-svg" })
                               .sub(/\A<\?xml[^>]*\?>/, "").html_safe
  end
end
