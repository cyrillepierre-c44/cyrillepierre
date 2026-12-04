require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "the public pages render" do
    [ root_path, operations_path, leadership_path, tech_path, realisations_path,
      legal_path, privacy_path ].each do |path|
      get path

      assert_response :success, "#{path} n'a pas répondu correctement"
    end
  end

  test "mentions legales name the publisher and the host" do
    get legal_path

    assert_response :success
    assert_select "h1", text: /Mentions/
    assert_includes @response.body, "Heroku"
    assert_includes @response.body, "Directeur de la publication"
  end

  test "mentions legales carry the identifiers required of a company" do
    get legal_path

    assert_includes @response.body, "Centaur Bike"
    assert_includes @response.body, "892 208 018 00010"
    assert_includes @response.body, "FR 52 892 208 018"
    assert_includes @response.body, "RCS"
    assert_includes @response.body, "capital"
    assert_select ".legal-todo", 0, "une valeur légale est encore en attente"
  end

  test "the privacy policy states the retention period and the LLM transfer" do
    get privacy_path

    assert_response :success
    assert_includes @response.body, "trois ans"
    assert_includes @response.body, "modèle de langage"
    assert_select ".legal-warning", 1
    assert_select ".legal-table tbody tr", minimum: 7
    assert_not_includes @response.body, "Mammouth"
  end

  # RGPD art. 14 : les prospects issus de la veille n'ont rien saisi sur le site, la politique doit
  # dire d'où viennent leurs données, pourquoi, et comment s'y opposer.
  test "the privacy policy covers the prospects found by the weekly watch" do
    get privacy_path

    assert_includes @response.body, "collectées indirectement"
    assert_includes @response.body, "article 14"
    assert_includes @response.body, "sources publiques"
    assert_includes @response.body, "« stop »"
    assert_includes @response.body, "Tavily"
    assert_includes @response.body, "Anthropic"
  end

  test "both legal pages link to each other" do
    get legal_path
    assert_select "a[href=?]", privacy_path

    get privacy_path
    assert_select "a[href=?]", legal_path
  end

  test "the footer links to both legal pages from any public page" do
    get root_path

    assert_select ".footer-copy a[href=?]", legal_path
    assert_select ".footer-copy a[href=?]", privacy_path
  end

  test "the contact form points to the privacy policy" do
    get contact_path

    assert_select ".cf-rgpd-notice a[href=?]", privacy_path
  end

  test "the CV page renders without the site layout" do
    get cv_path

    assert_response :success
    assert_select "nav.navbar-cp", 0
  end

  # La page CV n'utilise pas le gabarit du site : ses balises doivent être posées à la main,
  # et rien d'autre ne les protège d'une suppression accidentelle.
  test "the CV page carries its own indexing and sharing tags" do
    get cv_path

    assert_select "h1", 1
    assert_select "link[rel=canonical][href=?]", "https://www.cyrillepierre.com/cv"
    assert_select "meta[name=description]"
    assert_select "meta[property='og:image']"
    assert_select "script[type='application/ld+json']", 1
  end

  test "the CV states the identity and the reach of the master CV" do
    get cv_path

    assert_select "h1", text: /PIERRE/
    assert_includes @response.body, "Directeur Industriel"
    # TOEIC 835 (2002) retiré le 04/12/2026 à la demande de Cyrille : le score ne reflète plus son niveau.
    assert_select "#cv-lang-1-level", text: "Professionnel"
    refute_includes @response.body, "TOEIC"
    assert_includes @response.body, "Sept. 2025 → Aujourd'hui"
    assert_includes @response.body, "HEC Paris"
    assert_includes @response.body, "Green Belt Lean Six Sigma"
  end
  # Avant, les quatre pages de fond n'offraient qu'un lien vers le contact : un visiteur pas
  # encore prêt à écrire n'avait nulle part où aller, et les moteurs voyaient des culs-de-sac.
  test "each deep page offers a way onward other than the contact form" do
    { operations_path => [ realisations_path, tech_path, actus_path ],
      leadership_path => [ realisations_path, operations_path, actus_path ],
      tech_path => [ realisations_path, operations_path, actus_path ],
      realisations_path => [ operations_path, leadership_path, tech_path ],
      root_path => [ realisations_path, actus_path, cv_path ] }.each do |page, targets|
      get page

      assert_select ".related-list li", 3, "#{page} devrait proposer trois pages liées"
      targets.each do |target|
        assert_select ".related-link[href=?]", target, { count: 1 }, "#{page} ne renvoie pas vers #{target}"
      end
    end
  end

  test "the related links describe where they lead" do
    get operations_path

    assert_select ".related-link-title", text: "Les réalisations chiffrées"
    assert_select ".related-link-desc", minimum: 3
    assert_select ".related-link", text: /ici/i, count: 0
  end


  # La page est rendue depuis le catalogue : chaque réalisation y a sa carte, avec son numéro,
  # son titre public et son illustration.
  test "the realisations page shows one card per catalogue entry" do
    get realisations_path

    assert_select ".real-card", RealisationCatalog::ITEMS.size
    assert_select ".real-card svg", RealisationCatalog::ITEMS.size
    RealisationCatalog::ITEMS.each do |item|
      assert_select ".real-number", text: item[:id]
      assert_select ".real-card h3", text: RealisationCatalog.page_title(item)
    end
    assert_select ".real-pivots li", 4
    # Les ancres servent de cible aux liens de la note de diagnostic.
    RealisationCatalog::ITEMS.each { |item| assert_select ".real-card##{RealisationCatalog.anchor(item)}", 1 }
  end

  # L'offre dite publiquement (06/10/2026) : la démarche, les huit gaspillages depuis ConsultingOffer, le
  # parcours en tiroirs — et jamais un prix, qui n'appartient qu'à la proposition.
  test "the operations page states the offer, its eight wastes, and no price" do
    get operations_path

    assert_select "h2", text: "Des comptes au terrain"
    assert_select "h2", text: "Lire les pertes au-delà de la matière"
    ConsultingOffer::WASTES.each_value do |label, _definition|
      assert_select ".glass-card-title", text: label
    end
    assert_select "h2", text: "Un parcours en tiroirs, payé étape par étape"
    assert_no_match(/€ HT|7 000|11 000|33 000|1 400|1 250|1 100/, response.body)
    assert_includes response.body, "un jour par semaine sur plusieurs mois"
    assert_no_match(/premières semaines|court terme/, response.body)
  end

  test "the home page opens on the offer and promises no quick result" do
    get root_path

    assert_includes response.body, "je pars des comptes pour retrouver, dans l'atelier, le résultat qu'ils laissent entrevoir"
    assert_includes response.body, "je m'engage toujours en intrapreneur"
    assert_no_match(/premières semaines/, response.body)
    assert_includes response.body, "Sept 2025 – aujourd'hui"
    assert_no_match(/2 000 employés|−10% absentéisme/, response.body)
  end

  # --- carte de visite à faire scanner (accueil, téléphone) ------------------

  # Aucun test Rails ne voit le CSS : le bouton est masqué au-dessus de 992 px par la feuille de
  # style, ici on ne vérifie que le balisage et le câblage Stimulus.
  test "the home page offers the business card as a QR code in a dialog" do
    get root_path

    assert_select ".card-share[data-controller='card-dialog']" do
      assert_select "button.btn-cp-outline[data-action='card-dialog#open']", text: /Ma carte de visite/
      assert_select "dialog[data-card-dialog-target='dialog'] svg.card-qr-svg", 1
      assert_select "dialog a[href='#{vcard_path}'][data-turbo='false']"
    end
  end

  test "the business card is not offered on the other pages" do
    get operations_path

    assert_select ".card-share", 0
  end

  test "the card is also served as a contact file" do
    get vcard_path

    assert_response :success
    assert_equal "text/vcard; charset=utf-8", response.headers["Content-Type"]
    assert_includes response.headers["Content-Disposition"], BusinessCard::FILENAME
    assert_equal BusinessCard.vcard, response.body
  end
end
