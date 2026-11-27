require "test_helper"

# Le module ne fait que porter la clé, les modèles et les réglages, et construire le contexte
# RubyLLM : on vérifie que tout le monde lit bien au même endroit.
class LlmTest < ActiveSupport::TestCase
  Reply = Struct.new(:content, :finish_reason)

  class ChatDouble
    attr_reader :calls, :streamed

    def initialize(reply = nil)
      @calls = {}
      @reply = reply
    end

    %i[with_max_output_tokens with_headers with_provider_options].each do |name|
      define_method(name) do |value|
        @calls[name] = value
        self
      end
    end

    def ask(_prompt, &block)
      @streamed = block_given?
      @reply
    end
  end

  class ContextDouble
    attr_reader :options, :chat_double

    def chat(**options)
      @options = options
      @chat_double = ChatDouble.new
    end
  end

  def with_context(context = ContextDouble.new, config = Struct.new(:anthropic_api_key).new)
    RubyLLM.stub(:context, context, config) { yield context, config }
  end

  # Le modèle rapide relit et tient le chat de contact ; le brouillon du Studio part sur le plus
  # capable, et les deux doivent rester dans la liste proposée.
  test "the fast model proofreads, the strongest one drafts, both are offered in the Studio" do
    assert_equal Llm::FAST_MODEL, ContentGenerator::PROOFREADING_MODEL
    assert_equal "claude-fable-5-2", Generation::DEFAULT_LLM_MODEL
    assert_equal Generation::DEFAULT_LLM_MODEL, Generation.new.llm_model
    assert_includes Generation::LLM_MODELS.keys, Llm::FAST_MODEL
    assert_includes Generation::LLM_MODELS.keys, Generation::DEFAULT_LLM_MODEL
  end

  # Fin de la passerelle : plus aucun modèle d'un autre éditeur ne doit revenir dans la liste,
  # l'API d'Anthropic ne les sert pas.
  test "every model offered in the Studio is a Claude model" do
    assert Generation::LLM_MODELS.keys.all? { |id| id.start_with?("claude-") }
  end

  test "the messages endpoint hangs off the API base" do
    assert Llm::MESSAGES_URL.start_with?(Llm::API_BASE)
  end

  # La clé est posée explicitement : en CI la variable n'existe pas, et comparer deux nil ne
  # prouverait rien (Minitest le refuse d'ailleurs). Chaque worker de test est un processus,
  # la modification d'ENV ne fuit pas vers les autres.
  test "the context hands RubyLLM the Anthropic key from the environment" do
    original = ENV.fetch("ANTHROPIC_API_KEY", nil)
    ENV["ANTHROPIC_API_KEY"] = "cle-de-test"
    config = Struct.new(:anthropic_api_key).new
    RubyLLM.stub(:context, :context_double, config) { assert_equal :context_double, Llm.context }

    assert_equal "cle-de-test", config.anthropic_api_key
  ensure
    ENV["ANTHROPIC_API_KEY"] = original
  end

  # RubyLLM retombe à 4 096 tokens pour un modèle absent de son registre, réflexion comprise :
  # sans plafond explicite, une note de diagnostic sortirait coupée en plein mot.
  test "every chat goes to Anthropic with an explicit output ceiling" do
    with_context do |context|
      Llm.chat(model: Llm::FAST_MODEL)

      assert_equal({ model: Llm::FAST_MODEL, provider: :anthropic, assume_model_exists: true }, context.options)
      assert_equal Llm::MAX_OUTPUT_TOKENS, context.chat_double.calls[:with_max_output_tokens]
    end
  end

  # Haiku refuse le paramètre de repli ; les modèles de brouillon le portent, avec l'effort posé
  # en clair (le défaut d'Opus est un cran plus bas que celui de Fable).
  test "draft models carry the refusal fallback and a high effort, the fast model neither" do
    with_context do |context|
      Llm.chat(model: Llm::DRAFT_MODEL)
      assert_equal({ "anthropic-beta" => Llm::FALLBACK_BETA }, context.chat_double.calls[:with_headers])
      assert_equal "default", context.chat_double.calls[:with_provider_options][:fallbacks]
      assert_equal "high", context.chat_double.calls[:with_provider_options].dig(:output_config, :effort)

      Llm.chat(model: Llm::FAST_MODEL)
      assert_nil context.chat_double.calls[:with_headers]
      assert_nil context.chat_double.calls[:with_provider_options]
    end
  end

  test "ask streams and returns the text" do
    chat = ChatDouble.new(Reply.new("Bonjour", :stop))

    assert_equal "Bonjour", Llm.ask(chat, "question")
    assert chat.streamed, "un appel sans flux"
  end

  # Un refus arrive en HTTP 200 avec un texte vide : sans cette erreur, un brouillon vide serait
  # enregistré comme une génération réussie.
  test "a refusal raises instead of returning an empty text" do
    chat = ChatDouble.new(Reply.new("", :content_filter))

    assert_raises(Llm::Refused) { Llm.ask(chat, "question") }
  end
end
