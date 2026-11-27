Rails.application.routes.draw do
  devise_for :users, skip: [:registrations]
  root to: "pages#home"

  get "expertise-operationnelle", to: "pages#operations",    as: :operations
  get "leadership-transformation", to: "pages#leadership",   as: :leadership
  get "tech-ia",                   to: "pages#tech",         as: :tech
  get "realisations",              to: "pages#realisations",  as: :realisations
  get "cv",                        to: "pages#cv",            as: :cv
  get "carte",                     to: "pages#vcard",         as: :vcard, defaults: { format: "vcf" }

  get "manifest", to: "pwa#manifest", as: :pwa_manifest, defaults: { format: "json" }
  get "sitemap", to: "sitemaps#show", as: :sitemap, defaults: { format: "xml" }

  get "mentions-legales",             to: "pages#legal",   as: :legal
  get "politique-de-confidentialite", to: "pages#privacy", as: :privacy

  get  "contact",           to: "contacts#new",       as: :contact
  post "contact",           to: "contacts#create"
  post "contact/chat",           to: "contacts#chat",           as: :contact_chat
  post "contact/summarize",      to: "contacts#summarize",      as: :contact_summarize
  post "contact/infer_company",  to: "contacts#infer_company",  as: :contact_infer_company

  resources :actus, only: [:index, :show]

  get    "auth/linkedin",          to: "linkedin_auth#connect",    as: :linkedin_auth_connect
  get    "auth/linkedin/callback", to: "linkedin_auth#callback",   as: :linkedin_auth_callback
  delete "auth/linkedin",          to: "linkedin_auth#disconnect", as: :linkedin_auth_disconnect

  # Dépôts des routines cloud (jeton dans l'en-tête, pas de session) : signaux de veille, brief d'article.
  namespace :api do
    resources :veille_signals, only: :create
    resources :article_briefs, only: :create
    resource :veille_memory, only: :show, controller: "veille_memory"
  end

  namespace :studio do
    resources :prospects do
      member do
        patch :enrich
        patch :find_contacts
      end
    end
    resources :veille_signals, only: :index, path: "veille" do
      member do
        patch :keep
        patch :dismiss
      end
    end
    resources :veille_decisions, only: :update
    resources :generations do
      member do
        patch :regenerate
        patch :publish
        patch :unpublish
        patch :generate_visual
        patch :publish_to_linkedin
        get :document
        get :pdf
        get :docx
        patch :send_email
        patch :mark_sent
      end
    end
  end

  if Rails.env.development?
    mount LetterOpenerWeb::Engine, at: "/letter_opener"
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
