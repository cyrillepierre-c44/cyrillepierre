require "test_helper"

class VisualGeneratorTest < ActiveSupport::TestCase
  Reply = Struct.new(:content)
  JPEG = "\xFF\xD8\xFF\xE0fake-jpeg-bytes".b.freeze
  SCENE = "A shot-blasting cabinet, a gauge moving from red to green, thin gold lines on navy.".freeze

  # Premier temps : le modèle rapide écrit la scène. Le double capture le brief qu'il reçoit —
  # style, post, consigne de l'auteur, réalisation verrouillée — pour pouvoir l'inspecter.
  class FakePainter
    attr_reader :prompt, :instructions, :model

    def initialize(scene: SCENE, error: nil)
      @scene = scene
      @error = error
    end

    def chat(model:, **)
      @model = model
      self
    end

    def with_max_output_tokens(*) = self

    def with_instructions(text)
      @instructions = text
      self
    end

    def ask(prompt)
      @prompt = prompt
      raise @error if @error

      Reply.new(@scene)
    end
  end

  setup do
    @user = User.create!(email: "visual-#{SecureRandom.hex(4)}@example.com", password: "password123")
    @env = ENV.to_h.slice("CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_AI_TOKEN")
    ENV["CLOUDFLARE_ACCOUNT_ID"] = "compte-de-test"
    ENV["CLOUDFLARE_AI_TOKEN"] = "jeton-de-test"
  end

  teardown do
    %w[CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_AI_TOKEN].each { |key| ENV[key] = @env[key] }
  end

  def generation(**attrs)
    Generation.create!(user: @user, kind: :linkedin_post, output: "Un post sur la performance.", **attrs)
  end

  def image_url(model = Generation::IMAGE_MODELS.keys.first)
    CloudflareAi.run_url(model)
  end

  # Second temps : Cloudflare dessine la scène et rend l'image en base64.
  def with_painter(painter, model: Generation::IMAGE_MODELS.keys.first)
    stub_request(:post, image_url(model)).to_return(
      status: 200, body: { result: { image: Base64.strict_encode64(JPEG) }, success: true }.to_json
    )
    RubyLLM.stub(:context, painter, Struct.new(:anthropic_api_key).new) { yield }
  end

  test "attaches the generated image to the generation" do
    record = generation
    painter = FakePainter.new

    with_painter(painter) { VisualGenerator.call(record) }

    assert record.reload.visual.attached?
    assert_nil record.visual_error
    assert_equal "image/jpeg", record.visual.content_type
    assert_equal "visual.jpg", record.visual.filename.to_s
    assert_equal JPEG, record.visual.download
  end

  # Un modèle de diffusion ne lit pas un post : il reçoit la scène écrite par le modèle rapide,
  # jamais le brief brut, avec le jeton du compte.
  test "the fast model writes the scene and Cloudflare draws that scene, not the brief" do
    painter = FakePainter.new

    with_painter(painter) { VisualGenerator.call(generation) }

    assert_equal Llm::FAST_MODEL, painter.model
    assert_equal VisualGenerator::SCENE_INSTRUCTIONS, painter.instructions
    assert_requested(:post, image_url) do |req|
      req.headers["Authorization"] == "Bearer jeton-de-test" && req.body.include?(SCENE) &&
        req.body.exclude?("Un post sur la performance.")
    end
  end

  # Ce que la scène n'écrit pas n'existe pas pour le modèle d'image : la consigne qui la fait
  # naître doit répéter la charte et les interdits.
  test "the scene instructions restate the palette and forbid text and faces" do
    %w[#1a2332 #c9a961].each { |colour| assert_includes VisualGenerator::SCENE_INSTRUCTIONS, colour }
    assert_includes VisualGenerator::SCENE_INSTRUCTIONS, "no text"
    assert_includes VisualGenerator::SCENE_INSTRUCTIONS, "no facial features"
    assert_includes VisualGenerator::SCENE_INSTRUCTIONS, "no company name"
  end

  test "uses the image model chosen on the generation" do
    model = Generation::IMAGE_MODELS.keys.last

    with_painter(FakePainter.new, model: model) { VisualGenerator.call(generation(image_model: model)) }

    assert_requested :post, image_url(model)
  end

  test "the prompt carries the style rules and the post itself" do
    painter = FakePainter.new

    with_painter(painter) { VisualGenerator.call(generation(output: "Un post sur les horaires d'équipe.")) }

    assert_includes painter.prompt, VisualGenerator::STYLE_PROMPT.strip
    assert_includes painter.prompt, "Un post sur les horaires d'équipe."
  end

  # Réalisation verrouillée : le visuel doit s'inspirer de l'illustration existante du site,
  # d'où l'ajout du texte de la réalisation et de son visual_hint au prompt.
  test "a locked realisation adds its facts and its visual hint to the prompt" do
    item = RealisationCatalog::ITEMS.find { |i| i[:visual_hint].present? }
    painter = FakePainter.new

    with_painter(painter) { VisualGenerator.call(generation(realisation_id: item[:id])) }

    assert_includes painter.prompt, item[:titre]
    assert_includes painter.prompt, item[:visual_hint]
    assert_includes painter.prompt, item[:resultat]
  end

  # Dès qu'un brief est fourni, `assign_auto_realisation` ne verrouille plus de réalisation :
  # le modèle a choisi son angle librement, le visuel garde la même liberté.
  test "without a locked realisation the prompt stays free of catalogue constraints" do
    painter = FakePainter.new
    record = generation(input_text: "Parler de la refonte du planning d'équipe.")
    assert_nil record.realisation_id, "aucune réalisation ne doit être verrouillée avec un brief"

    with_painter(painter) { VisualGenerator.call(record) }

    assert_not_includes painter.prompt, "Réalisation précise à illustrer"
    assert_not_includes painter.prompt, "Inspiration pour la composition"
  end

  # Consigne de composition (21/10/2026) : le visual_hint décrit l'illustration du site, pas l'idée du
  # post. Un post sur ce que l'IA remplace (le bureau) et ce qu'elle ne remplace pas (l'atelier) était
  # revenu en image de l'application de la réalisation. La consigne de Cyrille passe avant la fiche.
  test "a visual brief is placed before the locked realisation and says it prevails" do
    item = RealisationCatalog::ITEMS.find { |i| i[:visual_hint].present? }
    painter = FakePainter.new
    record = generation(realisation_id: item[:id],
                        visual_brief: "À gauche un bureau vide où le code s'écrit seul, à droite l'atelier.")

    with_painter(painter) { VisualGenerator.call(record) }

    assert_includes painter.prompt, "CONSIGNE DE COMPOSITION DE L'AUTEUR"
    assert_includes painter.prompt, "À gauche un bureau vide où le code s'écrit seul, à droite l'atelier."
    assert_includes painter.prompt, "elle prime sur toute inspiration tirée du catalogue"
    assert_operator painter.prompt.index("CONSIGNE DE COMPOSITION"), :<, painter.prompt.index("Réalisation précise à illustrer")
    assert_operator painter.prompt.index("Post LinkedIn à illustrer"), :<, painter.prompt.index("CONSIGNE DE COMPOSITION")
  end

  test "without a visual brief the prompt carries no author instruction block" do
    painter = FakePainter.new

    with_painter(painter) { VisualGenerator.call(generation(visual_brief: "  ")) }

    assert_not_includes painter.prompt, "CONSIGNE DE COMPOSITION"
  end

  # Le catalogue impose un visual_hint pour chaque réalisation (toute nouvelle entrée doit
  # arriver avec son illustration SVG et son hint). Ce test couvre le repli si la règle venait
  # à être enfreinte : on garde les faits, on perd seulement l'inspiration de design.
  test "a realisation without a visual hint still contributes its facts" do
    item = RealisationCatalog::ITEMS.first.merge(visual_hint: nil)
    painter = FakePainter.new

    RealisationCatalog.stub(:find, item) do
      with_painter(painter) { VisualGenerator.call(generation(realisation_id: item[:id])) }
    end

    assert_includes painter.prompt, item[:titre]
    assert_not_includes painter.prompt, "Inspiration pour la composition"
  end

  # Une panne de génération d'image ne doit jamais faire échouer la création du contenu :
  # le texte est déjà écrit, seul le visuel manque.
  test "swallows a scene failure and returns the generation untouched" do
    record = generation
    painter = FakePainter.new(error: RuntimeError.new("API injoignable"))

    result = with_painter(painter) { VisualGenerator.call(record) }

    assert_equal record, result
    assert_not record.reload.visual.attached?
    assert_equal "Visuel non généré : API injoignable", result.visual_error
    assert_not_requested :post, image_url
  end

  test "an empty scene never reaches the image model" do
    record = generation

    with_painter(FakePainter.new(scene: "  ")) { VisualGenerator.call(record) }

    assert_not record.reload.visual.attached?
    assert_not_requested :post, image_url
  end

  # Quota du jour dépassé ou jeton révoqué : Cloudflare répond sans image, le texte reste intact.
  test "swallows a Cloudflare refusal and returns the generation untouched" do
    record = generation
    stub_request(:post, image_url).to_return(status: 429, body: { success: false, errors: [ { message: "quota" } ] }.to_json)

    result = RubyLLM.stub(:context, FakePainter.new, Struct.new(:anthropic_api_key).new) { VisualGenerator.call(record) }

    assert_equal record, result
    assert_not record.reload.visual.attached?
    assert_includes result.visual_error, "quota gratuit Cloudflare du jour est épuisé"
  end

  test "without the Cloudflare credentials nothing is sent" do
    ENV["CLOUDFLARE_AI_TOKEN"] = ""
    record = generation

    with_painter(FakePainter.new) { VisualGenerator.call(record) }

    assert_not record.reload.visual.attached?
    assert_not_requested :post, image_url
  end

  test "a PNG answer keeps its type and extension" do
    record = generation
    png = "\x89PNG\r\n\x1A\nfake".b
    stub_request(:post, image_url).to_return(status: 200, body: { result: { image: Base64.strict_encode64(png) } }.to_json)

    RubyLLM.stub(:context, FakePainter.new, Struct.new(:anthropic_api_key).new) { VisualGenerator.call(record) }

    assert_equal "image/png", record.reload.visual.content_type
    assert_equal "visual.png", record.visual.filename.to_s
  end
end
