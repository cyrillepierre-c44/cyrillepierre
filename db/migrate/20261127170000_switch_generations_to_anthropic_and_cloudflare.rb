# Fin de la passerelle Mammouth (27/11/2026) : le texte passe par l'API d'Anthropic, les visuels
# par Cloudflare Workers AI. Les générations existantes sont ramenées sur les modèles encore
# proposés, sinon elles échouent à la validation d'inclusion dès leur prochaine modification
# (un titre corrigé, une publication). Les modèles Claude gardent leur rang, tout le reste part
# sur le défaut. Aucun texte n'est touché : seul le modèle d'une éventuelle régénération change.
class SwitchGenerationsToAnthropicAndCloudflare < ActiveRecord::Migration[8.1]
  FABLE = "claude-fable-5-2".freeze
  FLUX = "@cf/black-forest-labs/flux-2-klein-9b".freeze

  def up
    change_column_default :generations, :llm_model, from: "claude-fable-5.1", to: FABLE
    change_column_default :generations, :image_model, from: "gemini-3-pro-image-preview", to: FLUX
    execute "UPDATE generations SET llm_model = 'claude-opus-5-5' WHERE llm_model = 'claude-opus-4-8'"
    execute "UPDATE generations SET llm_model = 'claude-sonnet-5-5' WHERE llm_model = 'claude-sonnet-4-6'"
    execute "UPDATE generations SET llm_model = '#{FABLE}' WHERE llm_model NOT IN " \
            "('#{FABLE}', 'claude-opus-5-5', 'claude-sonnet-5-5', 'claude-haiku-5-5')"
    execute "UPDATE generations SET image_model = '#{FLUX}' WHERE image_model NOT IN " \
            "('#{FLUX}', '@cf/black-forest-labs/flux-2-dev')"
  end

  # Les anciens modèles ne répondent plus : seuls les défauts de colonne reviennent.
  def down
    change_column_default :generations, :llm_model, from: FABLE, to: "claude-fable-5.1"
    change_column_default :generations, :image_model, from: FLUX, to: "gemini-3-pro-image-preview"
  end
end
