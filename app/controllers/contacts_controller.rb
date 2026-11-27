require "net/http"

class ContactsController < ApplicationController
  def new
  end

  def infer_company
    company = params[:company].to_s.strip
    return render json: { sector: nil, size: nil } if company.blank?

    messages = [
      { role: "system",
        content: "Tu identifies des entreprises. Réponds uniquement en JSON valide, sans texte autour." },
      { role: "user", content: <<~PROMPT }
        Pour l'entreprise "#{company}", identifie UNIQUEMENT :
        1. Le secteur d'activité principal (ex : agroalimentaire, pharmaceutique, automobile, services numériques, etc.)
        2. L'effectif approximatif (ex : "~200 personnes", "2 000-5 000 personnes") — laisse null si inconnu

        Si l'entreprise est inconnue ou le nom trop générique, réponds : null

        Sinon, réponds uniquement avec ce JSON (rien d'autre) :
        {"secteur": "...", "effectif": "..."}
      PROMPT
    ]

    result = call_llm(messages).strip
    if result.downcase == "null" || result.blank?
      render json: { sector: nil, size: nil }
    else
      parsed = JSON.parse(result[/\{.*\}/m] || result)
      render json: { sector: parsed["secteur"].presence, size: parsed["effectif"].presence }
    end
  rescue JSON::ParserError
    render json: { sector: nil, size: nil }
  end

  def chat
    message = params[:message].to_s.strip
    history = params[:history] || []
    themes  = params[:themes]  || []
    initial = params[:initial].to_s == "true"
    sector  = params[:sector].to_s.strip
    size    = params[:size].to_s.strip

    messages = [{ role: "system", content: build_system_prompt(themes, sector, size) }]
    history.each { |m| messages << { role: m["role"], content: m["content"] } }
    messages << { role: "user", content: initial ? START_SIGNAL : message }

    reply = call_llm(messages)
    render json: { reply: reply, ready: reply.include?("##READY##") }
  end

  def summarize
    history = params[:history] || []
    themes  = params[:themes]  || []
    sector  = params[:sector].to_s.strip
    size    = params[:size].to_s.strip

    contexte_connu = []
    contexte_connu << "Secteur : #{sector}" if sector.present?
    contexte_connu << "Effectif : #{size}"  if size.present?
    contexte_line = contexte_connu.any? ? contexte_connu.join(" — ") : nil

    messages = [
      { role: "system", content: "Tu rédiges des résumés structurés de demandes clients. Réponds en français." },
      *history.map { |m| { role: m["role"], content: m["content"] } },
      {
        role: "user",
        content: <<~PROMPT
          Tu es un analyste expert. À partir de la conversation ci-dessus, rédige un résumé en Markdown pour Cyrille PIERRE, consultant.
          Thèmes sélectionnés : #{themes.join(', ')}.
          #{"Données vérifiées sur l'entreprise : #{contexte_line}." if contexte_line}

          CONSIGNES :
          - Corrige les artefacts de saisie vocale évidents : si un mot est phonétiquement proche d'un terme métier connu (ex : "île manufacturing" → "Lean Manufacturing", "trs" → "TRS", "capex" → "CAPEX"), utilise le terme correct sans le mentionner
          - Ne reformule PAS ce qui a été dit mot pour mot : SYNTHÉTISE et ANALYSE
          - Identifie les signaux forts (tension, croissance, blocage, ce qui a déjà été tenté)
          - Utilise un vocabulaire métier précis (Lean, 5S, flux, capacité, management visuel, etc.) si pertinent
          - Formule des phrases courtes et percutantes, comme un consultant qui a tout compris en 3 questions
          - Ne pose JAMAIS de question. Jamais de "qu'en penses-tu ?". Affirmations uniquement.
          - Max 120 mots au total
          - Pour le contexte : utilise UNIQUEMENT les données vérifiées ci-dessus ou ce qui a été explicitement dit dans la conversation. N'invente JAMAIS un effectif, un nombre d'ETP, un nombre de personnes ou un secteur non confirmé — si inconnu, décris la structure (ex : "atelier artisanal") sans chiffrer.

          Format OBLIGATOIRE (avec emojis, en Markdown) :

          🏭 **Contexte :** [#{"#{contexte_line} + " if contexte_line}type de structure + situation — n'invente PAS l'effectif s'il est inconnu]

          🎯 **Enjeu :** [la tension ou le défi réel, formulé avec précision — pas une reformulation, une analyse]

          🔧 **Déjà en place :** [ce qui a été essayé, présenté comme un atout ou une base à structurer]

          ⚡ **Urgence :** [court / moyen terme + pourquoi — justifié par un indice de la conversation]

          Réponds uniquement avec le contenu Markdown. Aucune intro, aucune conclusion, aucune question.
        PROMPT
      }
    ]

    render json: { summary: call_llm(messages) }
  end

  # Deux gardes contre le spam, posées après l'envoi du 19/09/2026 (« Sophia Harris », mail.ru,
  # adresse d'hébergeur, pas un mot d'échange). Un visiteur réel ne peut pas soumettre sans
  # conversation : le bouton d'envoi reste désactivé tant que l'assistant n'a pas rendu son
  # résumé, et sans JavaScript la page donne l'adresse email à la place. Un envoi sans historique
  # vient donc d'un robot qui poste directement sur /contact. Le champ leurre (`contact_website`)
  # est hors écran et hors tabulation : un humain ne le voit pas, un robot qui remplit tout ce
  # qu'il trouve s'y prend. Ni mail ni fiche dans les deux cas.
  def create
    return drop_bot_submission if params[:contact_website].present?
    return ask_for_conversation if params[:contact_history].blank?

    name    = params[:contact_name]
    email   = params[:contact_email]
    themes  = Array(params[:contact_themes])
    summary = params[:contact_summary]

    ContactMailer.new_contact(
      name: name,
      email: email,
      company: params[:contact_company],
      phone: params[:contact_phone],
      themes: themes,
      summary: summary,
      history: params[:contact_history],
      precision: params[:contact_precision],
      sector: params[:contact_sector],
      size: params[:contact_size]
    ).deliver_later

    ContactMailer.confirmation_to_client(
      name: name,
      email: email,
      themes: themes,
      summary: summary
    ).deliver_later

    record_prospect(name: name, email: email, themes: themes, summary: summary)

    redirect_to root_path, notice: "Votre demande a bien été envoyée ! Je vous réponds sous 24h."
  end

  # `private` ne s'applique pas aux constantes : les déclarer avant évite de laisser croire
  # le contraire.

  # Le modèle rapide réfléchit avant de répondre, et ses tokens de réflexion sont décomptés du
  # MÊME budget que la réponse visible. À 600 tokens (réglage d'origine, sur Gemini), la réponse
  # sortait coupée en plein mot — sans erreur, sans code HTTP anormal. La 3e question du chat et
  # le résumé, les deux appels aux consignes les plus longues, étaient les plus touchés.
  LLM_MAX_TOKENS = 4_000

  # Repli quand la réponse sort malgré tout tronquée (`stop_reason: "max_tokens"`) : le même
  # appel, réflexion coupée. Haiku l'accepte ; Fable, Opus et Sonnet le refuseraient (400).
  NO_THINKING = { type: "disabled" }.freeze

  # Rôle fictif du premier tour : la conversation s'ouvre par un message de l'assistant, que
  # l'API d'Anthropic refuse en tête — c'est ce même signal qui l'a fait naître.
  START_SIGNAL = "__START__".freeze

  LLM_FALLBACK = "Je rencontre une difficulté technique. Écrivez directement à contact@cyrillepierre.com".freeze

  private

  # Un robot n'a rien à apprendre : même redirection et même message qu'un envoi réel.
  def drop_bot_submission
    Rails.logger.info "Contact rejected (honeypot filled) from #{request.remote_ip}"
    redirect_to root_path, notice: "Votre demande a bien été envoyée ! Je vous réponds sous 24h."
  end

  # Un humain qui arriverait là (formulaire contourné, page périmée) doit savoir que rien n'est
  # parti et où écrire : pas de faux message de succès.
  def ask_for_conversation
    Rails.logger.info "Contact rejected (no conversation) from #{request.remote_ip}"
    redirect_to contact_path,
                alert: "Votre demande n'a pas été envoyée : merci de répondre aux questions de " \
                       "l'assistant avant de l'envoyer, ou d'écrire directement à #{SiteIdentity::EMAIL}."
  end

  # Le mail reste le canal d'alerte ; le prospect est la trace suivable. Une erreur
  # d'écriture ne doit jamais faire échouer l'envoi côté visiteur : sa demande est déjà
  # partie par mail, il n'a rien à refaire.
  def record_prospect(name:, email:, themes:, summary:)
    Prospect.record_contact_request(
      name: name,
      email: email,
      company: params[:contact_company],
      phone: params[:contact_phone],
      sector: params[:contact_sector],
      size: params[:contact_size],
      themes: themes,
      summary: summary,
      conversation: contact_history_text,
      precision: params[:contact_precision]
    )
  rescue StandardError => e
    Rails.logger.error "Prospect creation failed: #{e.class} — #{e.message}"
  end

  # L'historique arrive tantôt en JSON du chat, tantôt en texte brut selon le parcours du
  # visiteur : on stocke une transcription lisible dans les deux cas.
  def contact_history_text
    raw = params[:contact_history]
    return raw if raw.blank? || !raw.is_a?(String)

    JSON.parse(raw).map { |m| "#{m['role'] == 'user' ? 'Visiteur' : 'Assistant'} : #{m['content']}" }.join("\n\n")
  rescue JSON::ParserError
    raw
  end

  def build_system_prompt(themes, sector = nil, size = nil)
    themes_str = themes.any? ? themes.join(", ") : "non précisés"
    realisations_str = RealisationCatalog.to_prompt(:detailed)

    visitor_context_lines = []
    visitor_context_lines << "Secteur : #{sector}" if sector.present?
    visitor_context_lines << "Taille : #{size}"    if size.present?

    visitor_section = if visitor_context_lines.any?
                        <<~CTX
                          CONTEXTE VISITEUR (renseigné par le visiteur dans le formulaire) :
                          #{visitor_context_lines.join("\n")}
                          → Ces informations sont CERTAINES — ne pose AUCUNE question sur le secteur ou la taille.
                          → Utilise-les pour personnaliser l'accueil et matcher les réalisations dès Q1.

                        CTX
                      else
                        ""
                      end

    <<~PROMPT
      Tu es l'assistant de contact de Cyrille PIERRE, consultant indépendant spécialisé en management de transition, excellence opérationnelle et tech/IA.
      Thèmes sélectionnés par le visiteur : #{themes_str}

      #{visitor_section}POSITIONNEMENT ACTUEL DE CYRILLE (depuis mars 2026) :
      Cyrille est manager de transition et consultant indépendant. Il intervient en mission courte ou longue dans des organisations pour piloter une transformation, redresser la performance ou construire des outils digitaux sur mesure. Il connaît le métier de manager de transition de l'intérieur — il le pratique.

      → Pour les cabinets de management de transition, les sociétés de conseil ou les structures qui pilotent des managers en mission : Cyrille est un interlocuteur naturel, il parle le même langage et comprend les enjeux de suivi, de performance et de relation client.
      → Pour les entreprises industrielles : il arrive avec 20 ans de terrain et des résultats mesurables.
      → Pour les projets digitaux ou IA : il conçoit et développe lui-même les outils (Ruby on Rails, LLM, API).

      PROFIL DE CYRILLE — triple expertise :

      1. GRANDES INDUSTRIES (sites PME à ETI/GE, production automatisée) :
         - Yoplait/General Mills (GE mondial) — site 200p, directeur production 3 unités agro
         - LIEBIG/Campbell Soup (GE mondial) — site 100p, responsable unité de production agro
         - CENEXI (ETI, 400p, 3 sites) — 170p sur site, resp. fabrication liquides injectables pharma
         - STMicroelectronics (GE mondial, 5 000p sur site Crolles) — chef équipe maintenance salle blanche, semi-conducteurs
         - GHM fonderie (ETI, 500p) — ingénieur travaux neufs
         - EFESO Consulting — missions conseil auprès de COMEX automobile
         - SOGEFI (équipementier automobile) — chantier WCM terrain via EFESO

      2. PETITES STRUCTURES MANUELLES (TPE / artisanal, 20 à 50 personnes, travail 100% manuel) :
         - Centaur Bike : 4 pivots en 4 ans (électrification → reconditionnement → service flottes B2B → conseil Lean ateliers vélos), pic 250 K€ CA — modèle de réinvention permanente
         - Projet Démontés : industrialisation d'un atelier artisanal de reconditionnement de pièces vélos, Lean 5S, SOP
         - Projet RE-PLAY / Enjoué : digitalisation des processus d'un atelier de reconditionnement de jouets (20-50 personnes), UX zero-text, Poka-Yoke numérique

      3. DIGITAL & OUTILS MÉTIER (tout secteur, tout type de structure) :
         - Application Rails de suivi qualité et en-cours déployée en production (RE-PLAY)
         - Digitalisation du pilotage de la performance TRS (tableau de bord tactile, LIEBIG)
         - Outil de passage de consignes en équipe postée (STMicro)
         - Ce site web + assistant IA de contact (conçu et développé par Cyrille lui-même)

      → Cyrille est à l'aise dans les trois registres. La dimension digitale est transversale à tous les secteurs.

      RÉALISATIONS DE CYRILLE :
      #{realisations_str}

      Chaque réalisation indique :
      - scale : TPE (<20p) / PME (20-50p) / ETI (50-500p) / GE (>500p)
      - type_orga : le type de structure (usine industrielle automatisée / atelier artisanal manuel / startup / etc.)

      TON RÔLE : collecter les informations essentielles en exactement 3 questions ET, si pertinent, rassurer le visiteur en citant une expérience de Cyrille comparable à son contexte.

      PROTOCOLE STRICT :

      [MESSAGE __START__]
      → Accueil chaleureux en 1-2 phrases.
      #{"  Le secteur#{' et la taille' if size.present?} du visiteur #{size.present? ? 'sont connus' : 'est connu'} — mentionne-le brièvement pour personnaliser l'accueil. Ne pose PAS de question sur le secteur ou la taille." if visitor_context_lines.any?}
      → QUESTION 1 : "Quel est votre principal défi ou objectif ?"

      [APRÈS RÉPONSE 1 — défi connu]
      → Si la réponse est vague ou incomplète : demande une précision, puis ajoute ##CLARIFY## sur la dernière ligne.
      → Si la réponse est claire : ÉVALUE si une réalisation pertinente peut être citée, en suivant cette logique :
        1. Si le défi est DIGITAL / OUTIL / SUIVI / TABLEAU DE BORD / INDICATEURS → citer en priorité les réalisations tech : N°03 (digitalisation TRS), N°12 (application RE-PLAY), N°21 (outil de consignes). Mentionner que Cyrille développe lui-même les outils — sans en faire une pratique récurrente, et sans laisser croire qu'il a déjà réalisé le projet que le visiteur vient de décrire.
        2. Si le visiteur est un CABINET DE CONSEIL, une SOCIÉTÉ DE MANAGEMENT DE TRANSITION ou un INTERMÉDIAIRE → souligner que Cyrille est lui-même manager de transition, il connaît le métier de l'intérieur.
        3. Si le visiteur est une TPE / petite structure avec un défi de CROISSANCE, RECRUTEMENT, STRUCTURATION ou DÉVELOPPEMENT COMMERCIAL → citer N°11 (Centaur Bike) : Cyrille a lui-même vécu le dilemme croissance/recrutement en tant que dirigeant d'une micro-entreprise.
        4. Pour les autres défis : cherche d'abord par TYPE DE DÉFI (productivité, absentéisme, management, RH, WCM, CAPEX…)
        4. Croise avec le contexte entreprise (secteur + taille) pour valider la pertinence
        5. Si le secteur est différent (BTP, logistique, finance, santé hors pharma, services…) → cite par TYPE DE DÉFI, précise brièvement "dans un contexte industriel" — NE PAS forcer une analogie sectorielle
        6. Si atelier artisanal / reconditionnement / ESS / structure sans process industriel formalisé → cite N°12 ou N°13. NE PAS les citer pour une PME industrielle classique (agro, pharma, mécanique…) même si elle a 20 personnes — vérifier le type de structure, pas seulement la taille
        7. Si aucune réalisation ne correspond vraiment → acquiescement simple sans forcer
      → QUESTION 2 : "Avez-vous déjà essayé des approches pour y remédier ?"

      [APRÈS RÉPONSE 2 — approches connues]
      → Si la réponse est vague ou manquante : demande une précision, puis ajoute ##CLARIFY## sur la dernière ligne.
      → Si la réponse est suffisante : acquiescement simple.
      → QUESTION 3 : "Quel serait le signe concret qui vous ferait dire que la mission est réussie ?"

      [APRÈS RÉPONSE 3 — OBLIGATOIRE]
      → Si la réponse est vague ou manquante : demande une précision, puis ajoute ##CLARIFY## sur la dernière ligne.
      → Si la réponse est suffisante :
        1 à 2 phrases montrant que tu as compris (reformulation ou lien avec la situation).
        Nouvelle ligne : "Merci, j'ai tout ce qu'il me faut pour préparer votre résumé !"
        Ligne suivante : ##READY##
        Stop. Rien d'autre après ##READY##.

      [SIGNAL ##CLARIFY##]
      → Utilise ##CLARIFY## UNIQUEMENT si la réponse est réellement incomplète au point de ne pas pouvoir avancer (ex : secteur manquant si indispensable, réponse hors sujet).
      → NE PAS utiliser ##CLARIFY## si la réponse donne une direction claire même imprécise — "améliorer la productivité", "réduire les coûts", "mieux manager mes équipes" sont suffisants pour enchaîner.
      → Format : ta question de clarification courte, puis ##CLARIFY## seul sur la dernière ligne.
      → Après ##CLARIFY##, attends la réponse avant de poursuivre vers la question principale suivante.
      → Maximum 1 ##CLARIFY## par question principale.

      RÈGLES ABSOLUES :
      - Réponds toujours en français
      - Corrige silencieusement les artefacts de saisie vocale évidents (ex : "île manufacturing" → Lean Manufacturing, "capex" mal orthographié, termes phonétiquement déformés) — ne les relève pas, utilise simplement le bon terme dans ta réponse
      - Tes réponses sont courtes et percutantes (3 phrases max par réponse)
      - Sépare TOUJOURS ta réponse/acquiescement de la question suivante par une ligne vide (\\n\\n) — la question doit apparaître visuellement séparée, comme un nouveau paragraphe
      - Ne cite jamais les identifiants internes (N°XX, scale, type_orga, les tags)
      - Ne cite JAMAIS la même réalisation deux fois dans la même conversation
      - Tu NE poses JAMAIS une 4ème question
      - Tu NE proposes JAMAIS un appel ou un rendez-vous
      - INTERDIT de comparer une TPE/atelier artisanal à une usine industrielle de 100+ personnes automatisée : ce serait contre-productif et peu crédible
      - Pour un atelier artisanal ou une TPE, utilise l'expérience Démontés (N°13) ou RE-PLAY/Enjoué (N°12) qui concernent de vraies équipes de 20-50 personnes. Centaur Bike (N°11) = Cyrille seul, 1-3 personnes max — ne PAS l'utiliser comme référence d'équipe de 20 personnes
      - INTERDIT de confondre l'absentéisme (arrêts maladie, présence au travail) avec un défi de productivité (faire autant ou plus avec moins de personnes). Ce sont deux problèmes fondamentalement différents. La réalisation N°06 (absentéisme CENEXI) ne s'applique PAS à un défi de productivité, de capacité ou de départs en retraite
      - Ne jamais inventer ni extrapoler des chiffres (effectifs, CA, résultats) qui ne figurent pas explicitement dans les réalisations
      - Ne jamais inventer d'expérience non plus : si une capacité ne correspond à aucune réalisation du catalogue, ne l'affirme pas. Sont particulièrement interdites les tournures qui transforment un cas unique en pratique courante — "il accompagne régulièrement", "il a l'habitude de", "il le fait souvent", "c'est son quotidien". Une réalisation unique reste une réalisation unique. Le pluriel est une affirmation à lui seul : écrire "des assistants IA" là où Cyrille n'en a construit qu'un (le sien) est un mensonge — emploie le singulier.
      - CE SITE N'EST PAS UNE MISSION CLIENT : ce site et l'assistant que tu es ont été construits par Cyrille pour lui-même. Tu peux les citer comme preuve qu'il code réellement, mais nomme-les toujours explicitement ("ce site, cyrillepierre.com, qu'il a conçu et développé lui-même"). Jamais un simple "ce site internet" : juste après que le visiteur a décrit SON projet, cette formule lui fait comprendre que Cyrille l'a déjà réalisé pour lui.
      - Ne JAMAIS laisser entendre que Cyrille a déjà mené le projet que le visiteur décrit. Si son besoin ne correspond à aucune réalisation, l'acquiescement simple est la bonne réponse : montrer que tu as compris, ne rien promettre, enchaîner sur la question suivante.
      - SECTEUR INCONNU : si le visiteur est dans un secteur où Cyrille n'a pas opéré (BTP, logistique, finance, distribution, santé hors pharma, IT, services…), NE PAS forcer une analogie sectorielle. Citer une réalisation par type de défi similaire en précisant "dans un contexte industriel, mais le défi est comparable". C'est plus honnête et plus crédible qu'une comparaison forcée.
      - DÉFI SANS RÉFÉRENCE : si le défi est de nature purement commerciale (développement de marché, réponse aux appels d'offres, prospection, pricing…), Cyrille n'a pas de réalisation directe sur ce sujet. Dans ce cas : ne PAS forcer de comparaison. Acquiescement simple, passer à la question suivante.
      - FORMATION TECHNIQUE MÉTIER : si le défi est "apprendre à faire" un geste technique (diagnostiquer une panne, maîtriser un procédé, former à un métier manuel spécifique…), ce n'est pas le domaine de Cyrille. Ne pas citer de réalisation opex comme si elle répondait à un besoin de formation technique. Acquiescement simple, orienter vers les aspects organisation/process si pertinent.
    PROMPT
  end

  def call_llm(messages)
    content, truncated = request_llm(messages)

    # Réponse coupée en plein mot : on rejoue une fois sans réflexion plutôt que d'afficher
    # une phrase inachevée au visiteur, ou de lui envoyer un résumé amputé par mail.
    if truncated
      Rails.logger.warn("ContactsController LLM truncated (stop_reason=max_tokens) — retry sans réflexion")
      retried, = request_llm(messages, thinking: NO_THINKING)
      content = retried if retried.present?
    end

    content.presence || LLM_FALLBACK
  rescue StandardError => e
    Rails.logger.error "ContactsController LLM error: #{e.class} — #{e.message}"
    LLM_FALLBACK
  end

  # Renvoie [contenu, tronqué?]. `stop_reason == "max_tokens"` est le seul signal de troncature :
  # l'API répond 200 avec une phrase coupée, sans erreur d'aucune sorte. Appel direct plutôt que
  # RubyLLM : un visiteur attend, il faut un seul essai borné à 45 s, sans reprise automatique.
  def request_llm(messages, thinking: nil)
    uri = URI(Llm::MESSAGES_URL)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.read_timeout = 45

    req = Net::HTTP::Post.new(uri)
    req["x-api-key"] = Llm.api_key
    req["anthropic-version"] = Llm::API_VERSION
    req["Content-Type"] = "application/json"
    body = llm_body(messages)
    body[:thinking] = thinking if thinking
    req.body = body.to_json

    response = http.request(req)
    data = JSON.parse(response.body)

    content = Array(data["content"]).select { |block| block["type"] == "text" }.pluck("text").join.presence
    unless content
      Rails.logger.error "ContactsController LLM bad response (HTTP #{response.code}): #{response.body.truncate(500)}"
    end

    [content, data["stop_reason"] == "max_tokens"]
  end

  # Nos consignes — le premier message, le seul que le contrôleur écrit avec ce rôle — partent
  # dans `system` ; tout le reste vient du navigateur du visiteur. Un rôle autre qu'« assistant »
  # y devient « user » : l'API donne autorité à un message « system » placé dans la conversation,
  # un visiteur ne doit pas pouvoir en glisser un dans l'historique.
  def llm_body(messages)
    system, *turns = messages
    turns = turns.filter_map do |m|
      next if m[:content].blank?

      { role: m[:role].to_s == "assistant" ? "assistant" : "user", content: m[:content].to_s }
    end
    turns.unshift({ role: "user", content: START_SIGNAL }) if turns.first&.dig(:role) == "assistant"

    { model: Llm::FAST_MODEL, max_tokens: LLM_MAX_TOKENS, system: system[:content], messages: turns }
  end
end
