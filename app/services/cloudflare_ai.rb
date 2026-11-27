require "net/http"

# Modèles d'image de Cloudflare Workers AI (27/11/2026) : Anthropic n'en propose pas, et l'offre
# gratuite de Cloudflare (10 000 « neurones » par jour, sans carte bancaire) couvre largement
# quelques visuels par semaine. Compte `CLOUDFLARE_ACCOUNT_ID`, jeton `CLOUDFLARE_AI_TOKEN`
# (droits « Workers AI » seuls, sans expiration). Quota dépassé = refus, jamais une facture.
module CloudflareAi
  API_BASE = "https://api.cloudflare.com/client/v4/accounts".freeze
  TIMEOUT = 120
  SIZE = 1024
  BOUNDARY = "----cyrillepierre-visuel".freeze

  class NotConfiguredError < StandardError; end

  # ⚠ Une image FLUX.2 coûte de l'ordre de deux mille neurones : le quota gratuit en donne trois
  # ou quatre par jour, pas des dizaines (27/11/2026, six images d'essai l'ont vidé). Il repart à
  # zéro à minuit UTC.
  class QuotaExceededError < StandardError; end

  Image = Struct.new(:to_blob, :mime_type)

  def self.run_url(model)
    "#{API_BASE}/#{ENV.fetch('CLOUDFLARE_ACCOUNT_ID', nil)}/ai/run/#{model}"
  end

  # Les modèles FLUX.2 attendent un formulaire multipart, pas du JSON, et rendent l'image en
  # base64 dans `result.image` — du JPEG, quoi qu'on demande.
  def self.paint(prompt, model:)
    token = ENV.fetch("CLOUDFLARE_AI_TOKEN", nil)
    if token.blank? || ENV["CLOUDFLARE_ACCOUNT_ID"].blank?
      raise NotConfiguredError, "CLOUDFLARE_ACCOUNT_ID ou CLOUDFLARE_AI_TOKEN absente"
    end

    uri = URI(run_url(model))
    request = Net::HTTP::Post.new(uri, "Authorization" => "Bearer #{token}",
                                       "Content-Type" => "multipart/form-data; boundary=#{BOUNDARY}")
    request.body = form_body(prompt: prompt, width: SIZE, height: SIZE)
    options = { use_ssl: true, open_timeout: 10, read_timeout: TIMEOUT }
    response = Net::HTTP.start(uri.host, uri.port, **options) { |http| http.request(request) }

    raise QuotaExceededError, "quota gratuit du jour épuisé" if response.code == "429"

    encoded = JSON.parse(response.body).dig("result", "image")
    raise "Cloudflare Workers AI HTTP #{response.code} — #{response.body.to_s.truncate(300)}" if encoded.blank?

    blob = Base64.decode64(encoded)
    Image.new(blob, blob.start_with?("\x89PNG".b) ? "image/png" : "image/jpeg")
  end

  def self.form_body(fields)
    parts = fields.map do |name, value|
      "--#{BOUNDARY}\r\nContent-Disposition: form-data; name=\"#{name}\"\r\n\r\n#{value}\r\n"
    end
    "#{parts.join}--#{BOUNDARY}--\r\n"
  end
end
