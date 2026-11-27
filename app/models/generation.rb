class Generation < ApplicationRecord
  ALLOWED_FILE_TYPES = %w[text/plain text/markdown application/pdf].freeze
  MAX_FILE_SIZE = 10.megabytes

  belongs_to :user
  belongs_to :prospect, optional: true
  # Un post LinkedIn peut promouvoir un article publié : c'est ce lien qui permet au prompt
  # d'y renvoyer, et donc au lecteur d'arriver sur une page de fond plutôt que sur un profil.
  belongs_to :source_article, class_name: "Generation", optional: true
  has_one_attached :source_file
  has_one_attached :visual

  # Not persisted — a one-off flag from the creation form telling the controller to also
  # generate a visual right after the text (see Studio::GenerationsController#create).
  attr_accessor :generate_visual

  # `article` : format long qui répond à une question précise, pensé pour être trouvé et cité.
  # `site_actu` reste la brève. Les deux se publient sur /actus.
  # `executive_brief` : la note de diagnostic dirigeant — un diagnostic chiffré tiré des comptes et du
  # terrain, SANS l'ordonnance (voir ContentGenerator::NO_PRESCRIPTION_RULE), pour donner à un PDG ou à
  # un board l'envie d'un entretien. Document privé, jamais publié, rendu imprimable par `document`.
  # `outreach_message` : le premier message à un décideur repéré par la veille — trois lignes qui
  # nomment la source publique du signal et posent une question. Il précède la note de diagnostic.
  enum :kind, { linkedin_post: 0, cover_letter: 1, site_actu: 2, commercial_proposal: 3, article: 4,
                executive_brief: 5, outreach_message: 6 }

  KIND_LABELS = {
    "linkedin_post" => "Post LinkedIn",
    "cover_letter" => "Lettre de motivation",
    "commercial_proposal" => "Proposition commerciale",
    "site_actu" => "Actu du site",
    "article" => "Article de fond",
    "executive_brief" => "Note de diagnostic dirigeant",
    "outreach_message" => "Message de premier contact"
  }.freeze
  enum :status, { draft: 0, generated: 1, published: 2 }
  enum :orientation, { consultant: 0, transition_management: 1, cdi_search: 2 }, prefix: true

  ORIENTATION_LABELS = {
    "consultant" => "Consultant (missions ponctuelles)",
    "transition_management" => "Manager de transition",
    "cdi_search" => "Recherche de poste en CDI"
  }.freeze

  STRUCTURED_KINDS = %w[cover_letter commercial_proposal executive_brief outreach_message].freeze
  # Les contenus dont Ruby relit les chiffres contre les sources (FigureAudit) : ceux qui partent
  # chez un dirigeant sans relecture. La proposition y est depuis le 05/10/2026 : un prix ou un gain
  # que le modèle aurait écrit malgré la consigne n'est dans aucune source, l'audit le retire.
  AUDITED_KINDS = %w[executive_brief outreach_message commercial_proposal].freeze
  SENT_VIA = { "linkedin" => "LinkedIn", "email" => "email" }.freeze

  # L'ordre est celui de l'affichage et de la réécriture par ContentGenerator#rebuild.
  SECTION_MARKERS = {
    final: "###VERSION_FINALE###",
    invitation: "###NOTE_INVITATION###",
    personalize: "###A_PERSONNALISER###",
    verify: "###A_VERIFIER###",
    short: "###VERSION_COURTE###"
  }.freeze

  # LinkedIn n'accepte, sans abonnement, qu'une note de 200 caractères avec une demande de mise en
  # relation — et c'est souvent le seul canal quand on ne peut pas écrire directement au décideur
  # (constaté le 23/09/2026 : 356 caractères refusés). Le modèle compte mal : Ruby mesure, et
  # ContentGenerator fait raccourcir ce qui dépasse.
  INVITATION_LIMIT = 200
  # Le message LinkedIn de premier contact : 90 mots, que le modèle dépassait aussi (93 sur la simulation
  # du 06/10/2026). Ruby compte, le modèle rapide raccourcit, comme pour la note d'invitation.
  MESSAGE_WORD_LIMIT = 90

  SECTION_LABELS = {
    final: "Version finale",
    invitation: "Note d'invitation",
    personalize: "Points à personnaliser",
    verify: "Éléments à vérifier",
    short: "Version courte"
  }.freeze

  # Pour la note de diagnostic, la quatrième section n'est pas un résumé mais la lettre qui
  # accompagne le document : le libellé doit le dire, sinon on l'enverrait comme un condensé. Et la
  # troisième n'est plus une liste à vérifier à la main : c'est le journal de la relecture
  # automatique des chiffres (FigureAudit, dans ContentGenerator).
  EXECUTIVE_BRIEF_SECTION_LABELS = SECTION_LABELS.merge(
    final: "La note (document imprimable)",
    verify: "Corrections automatiques",
    short: "Lettre d'accompagnement"
  ).freeze

  OUTREACH_SECTION_LABELS = SECTION_LABELS.merge(
    final: "Message LinkedIn",
    invitation: "Note d'invitation LinkedIn (#{INVITATION_LIMIT} caractères au plus)",
    verify: "Corrections automatiques",
    short: "Variante email (objet en première ligne)"
  ).freeze

  PROPOSAL_SECTION_LABELS = SECTION_LABELS.merge(
    final: "La proposition (conditions ajoutées automatiquement)",
    verify: "Corrections automatiques",
    short: "Mail d'envoi"
  ).freeze

  # value => label. Tous servis par l'API d'Anthropic en direct (`Llm`, 27/11/2026) : les
  # modèles d'autres éditeurs sont sortis de la liste avec la passerelle Mammouth, et une
  # migration a ramené les générations existantes sur ceux-ci (validation d'inclusion).
  LLM_MODELS = {
    "claude-fable-5-2" => "Claude Fable 5.2",
    "claude-opus-5-5" => "Claude Opus 5.5",
    "claude-sonnet-5-5" => "Claude Sonnet 5.5",
    "claude-haiku-5-5" => "Claude Haiku 5.5"
  }.freeze

  # Le brouillon part sur le modèle le plus capable (choix de Cyrille, 18/09/2026) : une note de
  # diagnostic ou un article se relisent moins quand ils sortent bons. La relecture orthographique
  # et l'assistant de contact restent sur le modèle rapide, `Llm::FAST_MODEL`.
  DEFAULT_LLM_MODEL = Llm::DRAFT_MODEL

  # Modèles d'image de Cloudflare Workers AI (`CloudflareAi`, offre gratuite). Le premier est le
  # défaut (VisualGenerator et défaut de colonne). Essai du 27/11/2026 sur un post réel : FLUX.2
  # klein tient le trait doré sur fond marine, FLUX.2 dev détaille plus mais assombrit le fond.
  # FLUX.1 schnell est écarté à dessein : aplats jaunes et personnages blancs pleins.
  IMAGE_MODELS = {
    "@cf/black-forest-labs/flux-2-klein-9b" => "FLUX.2 klein",
    "@cf/black-forest-labs/flux-2-dev" => "FLUX.2 dev (plus détaillé)"
  }.freeze

  # Raison du dernier échec de visuel, posée par VisualGenerator pour la requête en cours
  # (non persistée) : le contrôleur l'affiche à la place de « Visuel généré. ».
  attr_accessor :visual_error

  validates :kind, presence: true
  validates :llm_model, inclusion: { in: LLM_MODELS.keys }
  validates :image_model, inclusion: { in: IMAGE_MODELS.keys }
  validate :source_file_is_acceptable
  validate :source_article_is_a_published_article

  before_save :assign_auto_realisation, if: :linkedin_post?

  PUBLISHABLE_KINDS = %w[site_actu article].freeze

  scope :published_on_site,
        -> { where(kind: PUBLISHABLE_KINDS, status: :published).order(published_at: :desc) }

  def publishable?
    kind.in?(PUBLISHABLE_KINDS)
  end

  # Titre visible et cliquable dans une liste ou un résultat de recherche : un article sans
  # titre n'a aucune chance d'être cité, autant le signaler par un repli explicite.
  def display_title
    title.presence || default_title
  end

  def default_title
    return "Article sans titre" if article?
    return "Note de diagnostic" if executive_brief?
    return "Premier contact" if outreach_message?

    "Actualité"
  end

  # Libellé de la pastille sur /actus. Une pastille sur les seuls articles laissait croire que
  # les autres entrées n'étaient pas classées : le lecteur doit savoir dans les deux cas s'il
  # ouvre trois lignes ou mille mots.
  def kind_label
    article? ? "Article" : "Actu"
  end

  # Libellé du type dans le Studio, en français ; `kind.humanize` donnait « Executive brief ».
  def kind_name
    KIND_LABELS.fetch(kind, kind.humanize)
  end

  def section_labels
    return EXECUTIVE_BRIEF_SECTION_LABELS if executive_brief?
    return OUTREACH_SECTION_LABELS if outreach_message?
    return PROPOSAL_SECTION_LABELS if commercial_proposal?

    SECTION_LABELS
  end

  def audited?
    kind.in?(AUDITED_KINDS)
  end

  # Les documents qui se remettent à un dirigeant : la note de diagnostic, et depuis le 05/10/2026 la
  # proposition, que Cyrille veut pouvoir laisser en main propre. Même rendu PDF et même aperçu.
  PRINTABLE_KINDS = %w[executive_brief commercial_proposal].freeze

  def printable?
    kind.in?(PRINTABLE_KINDS) && output.present?
  end

  # La variante email tient dans la quatrième section : « Objet : … » sur la première ligne, le
  # corps ensuite. Sans objet lisible, le message part avec un objet de repli plutôt que vide.
  def email_subject
    line = sections[:short].to_s.lines.first.to_s.strip
    subject = line[/\A\s*objet\s*:\s*(.+)\z/i, 1]
    subject.presence || "Prise de contact — #{prospect&.display_company}"
  end

  def email_body
    lines = sections[:short].to_s.lines
    lines.shift if lines.first.to_s.match?(/\A\s*objet\s*:/i)
    lines.join.strip
  end

  def invitation_note
    sections[:invitation]
  end

  def invitation_too_long?
    invitation_note.to_s.length > INVITATION_LIMIT
  end

  def message_word_count
    sections[:final].to_s.split.size
  end

  def message_too_long?
    message_word_count > MESSAGE_WORD_LIMIT
  end

  def email_sendable?
    outreach_message? && generated? && output.present? && prospect&.email.present?
  end

  def sent?
    sent_at.present?
  end

  # Le message est parti : la génération le retient, et la fiche prospect devient le journal du
  # contact (date, canal, relance dans une semaine).
  def mark_sent!(via)
    transaction do
      update!(sent_at: Time.current, sent_via: via)
      prospect&.log_first_contact!(via: SENT_VIA.fetch(via, via), generation: self)
    end
  end

  def excerpt(length: 220)
    ArticleFormatter.plain_text(output).truncate(length)
  end

  # Vrai tant que la tâche de fond n'a pas rendu la main. Au-delà de ce délai on considère
  # qu'elle a échoué : sans cette borne, une page resterait en attente indéfiniment. Quinze
  # minutes, pas cinq : une note de diagnostic sur Fable 5.1 avec sa passe de correction a pris
  # 8 min 28 s le 18/09/2026, et la page annonçait un échec alors que la tâche finissait.
  GENERATION_TIMEOUT = 15.minutes

  def generating?
    generating_since.present? && generating_since > GENERATION_TIMEOUT.ago
  end

  def generation_stalled?
    generating_since.present? && generating_since <= GENERATION_TIMEOUT.ago
  end

  def structured_output?
    kind.in?(STRUCTURED_KINDS)
  end

  # Adresse publique de la page, pour qu'un post LinkedIn puisse y renvoyer.
  def public_url
    "#{StructuredData::HOST}#{Rails.application.routes.url_helpers.actu_path(self)}"
  end

  # La réalisation imposée à un post sans source, par rotation (assign_auto_realisation) ou
  # choix manuel dans le formulaire. Les deux générateurs, texte et visuel, la lisent ici.
  def locked_realisation
    RealisationCatalog.find(realisation_id) if realisation_id.present?
  end

  def linkedin_post_url
    return if linkedin_post_urn.blank?

    "https://www.linkedin.com/feed/update/#{linkedin_post_urn}/"
  end

  # Splits the LLM output into labelled sections when the prompt asked for the
  # ###MARKER### format (cover letters, commercial proposals). Falls back to a
  # single "final" section if the markers are missing (e.g. generation failed).
  def sections
    return { final: output.to_s } unless structured_output?

    marker_to_key = SECTION_MARKERS.invert
    parts = output.to_s.split(Regexp.union(SECTION_MARKERS.values)).map(&:strip)
    markers_found = output.to_s.scan(Regexp.union(SECTION_MARKERS.values))

    result = {}
    markers_found.each_with_index do |marker, index|
      content = parts[index + 1]
      result[marker_to_key[marker]] = content if content.present?
    end

    result.presence || { final: output.to_s }
  end

  private

  # When a LinkedIn post has no source to work from, the model would otherwise invent
  # both the topic and the realisation to cite — pick one upfront instead, so the prompt
  # can frame the post around it (see ContentGenerator#linkedin_post_prompt).
  def assign_auto_realisation
    return if realisation_id.present?
    # Un post tiré d'un article a déjà son sujet : lui imposer une réalisation par rotation le
    # ferait parler d'autre chose que de l'article qu'il est censé faire lire.
    return if source_article_id.present?
    return if input_text.present? || input_url.present? || source_file.attached?

    recent_ids = user.generations.where(kind: :linkedin_post).where.not(realisation_id: [nil, ""])
                     .order(created_at: :desc).limit(10).pluck(:realisation_id)
    self.realisation_id = RealisationCatalog.pick_unused(exclude_ids: recent_ids)
  end

  def source_article_is_a_published_article
    return if source_article.blank?

    errors.add(:source_article, "doit être un article publié") unless source_article.article? &&
                                                                      source_article.published?
  end

  def source_file_is_acceptable
    return unless source_file.attached?

    unless source_file.content_type.in?(ALLOWED_FILE_TYPES)
      errors.add(:source_file, "doit être un fichier texte, markdown ou PDF")
    end

    return unless source_file.byte_size > MAX_FILE_SIZE

    errors.add(:source_file, "doit faire moins de 10 Mo")
  end
end
