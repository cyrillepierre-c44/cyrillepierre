# Generates an illustration to accompany a LinkedIn post, in two steps since 27/11/2026: the fast
# Claude model reads the brief (style, post, author instruction, locked realisation) and writes the
# scene, then a Cloudflare Workers AI image model draws it. A diffusion model does not read a post
# and decide what to show, the way the multimodal Gemini models of the former gateway did — handed
# the raw brief, it draws a muddle of everything it mentions.
class VisualGenerator
  # ⚠ Le trait doré, le fond marine et « sans texte ni visage » sont répétés ici mot pour mot :
  # c'est la scène, pas le brief, que le modèle d'image reçoit. Ce qui n'y est pas écrit n'existe pas.
  SCENE_INSTRUCTIONS = <<~TXT.freeze
    You write prompts for a text-to-image diffusion model. From the brief (style rules, a LinkedIn
    post, sometimes an author's composition instruction and a specific realisation), write ONE
    English image prompt of at most 120 words describing a single concrete scene that matches the
    actual subject of the post. When the brief carries an author's composition instruction, the
    scene follows it before anything else. Always restate the style in the prompt: flat minimalist
    line-art, dark navy (#1a2332) background, thin gold (#c9a961) lines only, one gauge or bar chart
    with red-to-green accents as the only other colours, faceless pictogram figures (plain round
    heads, no facial features), generous empty space, no text, no letters, no numbers, no logos,
    no company name. Output the prompt only, nothing before or after it.
  TXT

  STYLE_PROMPT = <<~TXT
    Flat minimalist line-art illustration, dark navy (#1a2332) background, gold (#c9a961) lines only.
    Pick concrete visual elements that genuinely match the SPECIFIC subject described below — read it
    carefully first. Examples of how the scene should adapt: a production line/conveyor/machinery for a
    post about machines or production performance; a planning board, calendar grid or roster for a post
    about staffing, shifts or working hours; an org chart, meeting table or HR-style folder/badge icons
    for a post about people management, negotiation or training; a supply chain/truck/warehouse scene for
    logistics. Never default to factory machinery if the subject is actually about people, schedules or
    organisation — never a generic abstract tech/network/globe illustration either.
    Include a concrete visual metaphor for a measurable improvement tied to the result described below:
    a screen or dashboard showing a bar chart where one bar is clearly cut in half versus the other, or a
    gauge needle moving from a red zone to a green zone. This gauge/chart may use red, yellow and green
    accents — every other element of the illustration stays navy/gold only.
    No text, no readable letters or numbers. People, if shown at all, must be simple faceless
    silhouettes or icons (no eyes, no nose, no mouth, no facial features, no head profile outline) —
    like a generic pictogram, never a recognisable human face or profile.
  TXT

  def self.call(generation)
    new(generation).call
  end

  def initialize(generation)
    @generation = generation
  end

  def call
    image = CloudflareAi.paint(scene, model: image_model)
    extension = image.mime_type == "image/png" ? "png" : "jpg"
    generation.visual.attach(io: StringIO.new(image.to_blob), filename: "visual.#{extension}",
                             content_type: image.mime_type)
    generation
  rescue StandardError => e
    Rails.logger.error "VisualGenerator error: #{e.class} — #{e.message}"
    generation.visual_error = failure_message(e)
    generation
  end

  private

  attr_reader :generation

  delegate :locked_realisation, to: :generation

  def image_model
    generation.image_model.presence || Generation::IMAGE_MODELS.keys.first
  end

  # Dit à la page pourquoi il n'y a pas d'image : « Visuel généré. » s'affichait même sur un échec.
  def failure_message(error)
    if error.is_a?(CloudflareAi::QuotaExceededError)
      "Visuel non généré : le quota gratuit Cloudflare du jour est épuisé (trois ou quatre images par jour). " \
        "Il repart à zéro à minuit UTC."
    else
      "Visuel non généré : #{error.message.truncate(200)}"
    end
  end

  def scene
    text = Llm.ask(Llm.chat(model: Llm::FAST_MODEL).with_instructions(SCENE_INSTRUCTIONS), prompt).strip
    raise "scène vide" if text.blank?

    text
  end

  # The generated post itself is the primary indication of what to depict — it carries the
  # actual angle/narrative the LLM chose, which the bare catalogue facts don't (especially when
  # a brief steered the post toward a specific framing). When a specific realisation is locked
  # (manual choice or auto-rotation — see Generation#assign_auto_realisation), its full text and
  # the visual_hint describing its bespoke /realisations page illustration are added on top, so
  # the image takes inspiration from the site's existing design instead of improvising. When no
  # realisation is locked (a brief steered the LLM to pick its own angle freely), none of this
  # applies — the model gets full creative freedom from the post text alone.
  # A visual brief written by Cyrille on the generation page (21/10/2026) comes BEFORE the locked
  # realisation and overrides its visual_hint: the hint describes the site's illustration of the
  # realisation, not the idea of the post. The first time it mattered, a post about what AI replaces
  # (the desk) and what it does not (the shop floor) came back as a picture of the realisation's app.
  def prompt
    parts = [STYLE_PROMPT, "Post LinkedIn à illustrer :\n#{generation.output}"]
    parts << visual_brief_block if generation.visual_brief.present?
    parts << locked_realisation_inspiration if locked_realisation
    parts.join("\n\n")
  end

  def visual_brief_block
    <<~TXT
      CONSIGNE DE COMPOSITION DE L'AUTEUR — elle prime sur toute inspiration tirée du catalogue ci-dessous
      (la scène, ses éléments et leur disposition suivent cette consigne ; le style reste celui défini plus haut) :
      #{generation.visual_brief.strip}
    TXT
  end

  def locked_realisation_inspiration
    r = locked_realisation
    if r[:visual_hint].present?
      hint_line = "Inspiration pour la composition (illustration existante de cette réalisation sur le " \
                  "site, à réinterpréter dans le style ci-dessus, jamais à copier littéralement) : " \
                  "#{r[:visual_hint]}"
    end

    <<~TXT
      Réalisation précise à illustrer (texte complet, faits à respecter pour la scène — ne jamais faire
      apparaître de nom d'entreprise réel, même sous forme de logo ou de couleurs de marque) :
      #{r[:titre]} — #{r[:scale]}, #{r[:type_orga]} — résultat mesuré : #{r[:resultat]}
      #{hint_line}
    TXT
  end
end
