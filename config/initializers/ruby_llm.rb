# Configuration globale de RubyLLM, alignée sur le module Llm (app/services/llm.rb), par lequel
# passent tous les appels des services. Un initialiseur s'exécute avant le chargement
# automatique de app/ : d'où le `to_prepare`, qui attend que les constantes soient visibles.
Rails.application.config.to_prepare do
  RubyLLM.configure do |config|
    config.anthropic_api_key = Llm.api_key
  end
end
