# Le seul fournisseur de texte du site : l'API d'Anthropic, en direct (27/11/2026, fin de
# l'abonnement à la passerelle Mammouth). Clé, modèles et réglages vivent ici et nulle part
# ailleurs — Studio, relecture, recherche du décideur, assistant de contact, scène des visuels.
module Llm
  API_BASE = "https://api.anthropic.com".freeze
  MESSAGES_URL = "#{API_BASE}/v1/messages".freeze
  API_VERSION = "2023-06-01".freeze

  # Le brouillon du Studio part sur le plus capable ; tout ce qui n'a pas de raison d'en choisir
  # un autre (relecture, assistant de contact, noms à relever, scène d'un visuel) sur le rapide.
  DRAFT_MODEL = "claude-fable-5-2".freeze
  FAST_MODEL = "claude-haiku-5-5".freeze

  # ⚠ La réflexion est décomptée du MÊME budget que la réponse visible, et RubyLLM retombe à
  # 4 096 tokens pour un modèle absent de son registre (`assume_model_exists`) : une note de
  # diagnostic sortirait coupée en plein mot, sans erreur. Le plafond est donc posé ici, pour
  # chaque appel. Il suppose le flux (`Llm.ask`) : une réponse aussi longue hors flux expire.
  MAX_OUTPUT_TOKENS = 32_000

  # Un refus des filtres de sécurité arrive en HTTP 200 avec un texte vide. Sur les modèles qui
  # l'acceptent, l'API rejoue alors d'elle-même la requête sur un modèle de repli ; Haiku n'a pas
  # ce mécanisme et refuse le paramètre.
  FALLBACK_BETA = "server-side-fallback-2026-07-01".freeze
  DRAFT_OPTIONS = { fallbacks: "default", output_config: { effort: "high" } }.freeze

  class Refused < StandardError; end

  # Les appels RubyLLM passent tous par ce contexte plutôt que par la configuration globale :
  # les tests le doublent en substituant `RubyLLM.context`, un point d'entrée unique.
  def self.context
    RubyLLM.context { |config| config.anthropic_api_key = api_key }
  end

  def self.chat(model:)
    chat = context.chat(model: model, provider: :anthropic, assume_model_exists: true)
                  .with_max_output_tokens(MAX_OUTPUT_TOKENS)
    return chat if model == FAST_MODEL

    chat.with_headers("anthropic-beta" => FALLBACK_BETA).with_provider_options(DRAFT_OPTIONS)
  end

  # Toujours en flux : Fable réfléchit parfois plusieurs minutes avant son premier mot, et une
  # requête muette aussi longtemps finit coupée par un intermédiaire (le 18/09/2026, une note
  # est morte ainsi à 125 s, facturée sans rien rendre). RubyLLM rend le message complet une
  # fois le flux terminé.
  def self.ask(chat, prompt)
    reply = chat.ask(prompt) { |_chunk| nil }
    raise Refused, "le modèle a refusé de répondre (filtre de sécurité)" if reply.try(:finish_reason) == :content_filter

    reply.content.to_s
  end

  def self.api_key
    ENV.fetch("ANTHROPIC_API_KEY", nil)
  end
end
