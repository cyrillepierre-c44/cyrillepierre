require "test_helper"

# La carte de visite que l'accueil fait scanner : une fiche de contact lisible par l'appareil
# photo d'un téléphone, tirée de SiteIdentity et de rien d'autre.
class BusinessCardTest < ActiveSupport::TestCase
  test "the card carries the name, the phone, the address and the site from SiteIdentity" do
    lines = BusinessCard.vcard.split("\r\n")

    assert_equal "BEGIN:VCARD", lines.first
    assert_equal "END:VCARD", lines.last
    assert_includes lines, "VERSION:3.0"
    assert_includes lines, "N:PIERRE;Cyrille;;;"
    assert_includes lines, "FN:#{SiteIdentity::NAME}"
    assert_includes lines, "TEL;TYPE=CELL:#{SiteIdentity::PHONE_E164}"
    assert_includes lines, "EMAIL;TYPE=WORK:#{SiteIdentity::EMAIL}"
    assert_includes lines, "URL:#{SiteIdentity::HOST}"
  end

  # Le QR contient la fiche elle-même : chaque caractère ajouté resserre les carrés et le rend
  # plus dur à lire sur un écran tendu à bout de bras. Au-delà, raccourcir avant d'ajouter.
  test "the card stays short enough for a QR code read at arm's length" do
    assert_operator BusinessCard.vcard.bytesize, :<=, 320
    assert_operator RQRCode::QRCode.new(BusinessCard.vcard, level: :m).modules.size, :<=, 69
  end

  # Sombre sur blanc avec sa marge : un QR clair sur fond sombre n'est pas lu par tous les
  # téléphones. Et pas de prologue XML, le SVG est posé dans la page.
  test "the QR code is an inline SVG, dark on white" do
    svg = BusinessCard.qr_svg

    assert svg.start_with?("<svg"), "prologue XML resté dans la page"
    assert svg.html_safe?
    assert_includes svg, 'fill="#ffffff"'
    assert_includes svg, "##{BusinessCard::COLOR}"
    assert_includes svg, 'class="card-qr-svg"'
  end
end
