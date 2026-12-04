source "https://rubygems.org"

ruby "3.3.9"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.3"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[windows jruby]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
# 2.x depuis le 04/12/2026 : deux avis critiques (GHSA-jm85-wxjw-3vv5, GHSA-v99p-m5vm-fqqc) sur la 1.x.
# Aucune variante dans l'application : le gem reste pour le jour où il en faudra une.
gem "image_processing", "~> 2.0", ">= 2.0.3"

gem "ruby_llm"

# Authentication & authorization for the content studio
gem "devise"
gem "pundit"
# HTML parsing for URL scraping (was only a transitive dependency before)
gem "nokogiri"
# Text extraction from uploaded PDF files (pure Ruby, no native dependency)
gem "pdf-reader"
# La note de diagnostic en PDF paginé A4, générée côté serveur (pure Ruby, polices vendorées
# dans vendor/fonts — les polices intégrées de Prawn ne couvrent pas « → », « × » ou « ≈ »)
gem "prawn"
# La note et la proposition en Word (GenerationDocx) : un .docx est une archive zip de fichiers XML.
gem "rubyzip", require: "zip"
# Prawn exige `matrix`, gem « bundled » de Ruby 3.1+ qui n'est plus chargeable sans être déclarée.
# En local elle arrivait par Capybara (groupe test) ; en production elle manquait, et Heroku
# refusait le build (« error while trying to load the gem 'prawn' »).
gem "matrix"
# Active Storage backend in production — Heroku's filesystem is ephemeral, so :local would
# lose uploaded/generated files on every deploy or dyno restart.
gem "cloudinary"
# HTTP client for the LinkedIn OAuth + publishing API (was only a transitive dependency before)
gem "faraday"
# Error tracking in production (no-op unless SENTRY_DSN is set)
gem "sentry-ruby"
gem "sentry-rails"
# Rate limiting — the contact chatbot endpoints call a paid LLM API on every request
gem "rack-attack"

gem "sprockets-rails"
gem "bootstrap", "~> 5.3"
gem "autoprefixer-rails"
gem "font-awesome-sass", "~> 6.1"
gem "simple_form", github: "heartcombo/simple_form"
gem "sassc-rails"

group :development, :test do
  gem "dotenv-rails"
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[mri windows], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :development do
  gem "web-console"
  gem "letter_opener_web"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"

  # Test coverage reporting
  gem "simplecov", require: false

  # Stubs outgoing HTTP so the suite never touches Mammouth, LinkedIn or Cloudinary
  gem "webmock", require: false

  # Object#stub and Minitest::Mock, extracted out of minitest in its 6.0 release
  gem "minitest-mock", require: false
end

gem "rqrcode", "~> 3.2"
