# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Stack

Rails 8.1 / PostgreSQL / Puma. Generated from the [Le Wagon rails-templates](https://github.com/lewagon/rails-templates).

Frontend: Bootstrap 5.3, importmap (no Node/webpack — JS is loaded via `config/importmap.rb`), Stimulus, Turbo, Font Awesome 6, simple_form.

## Commands

```bash
bin/setup              # install gems, create & migrate DB
rails s                # start server (or bin/dev for Procfile)
rails c                # console
rails db:migrate
rails test             # full test suite
rails test test/models/foo_test.rb  # single test file
bin/rubocop            # lint
bin/ci                 # full CI: setup → rubocop → brakeman → bundler-audit → importmap audit → tests → seed test
```

## Architecture notes

**JavaScript**: importmap-only — add packages with `bin/importmap pin <package>`, not npm. Stimulus controllers live in `app/javascript/controllers/`; `index.js` auto-registers them. Bootstrap and Popper are imported in `application.js`.

**Background/cache/cable**: production uses four separate PostgreSQL databases (primary, cache, queue, cable) via solid_cache, solid_queue, solid_cable. In development/test a single DB is used.

**Deployment**: Heroku. Deploy with `git push heroku master`. App Heroku : `cyrillepierre`. Site en production : **cyrillepierre.com** (pas cyrillepierre.fr). Les migrations tournent via la `release` phase du `Procfile`. `config.force_ssl` est actif ; **`assume_ssl` doit rester désactivé** sur Heroku (le routeur envoie déjà `X-Forwarded-Proto` ; l'activer empêche la redirection HTTP→HTTPS de se déclencher).

**Push et déploiement autonomes (autorisés par Cyrille le 06/10/2026)** : après un commit, Claude pousse seul
`git push` puis `git push heroku master` **si et seulement si** la suite complète est verte (ligne exacte
« 0 failures, 0 errors », lue dans le journal, enchaînée avec `&&`) et RuboCop sans remarque ; puis il vérifie que
la dernière version Heroku porte le commit (`heroku releases -a cyrillepierre -n 1`) et le dit. **Il demande
avant** : toute migration de base de données (elle s'exécute en production à la release), tout `--force`
(jamais sans Cyrille), et il s'arrête en montrant l'erreur si la CI GitHub ou la release Heroku échoue.

**DNS / domaine nu** : depuis le 09/08/2026, les DNS sont **délégués à Cloudflare** (plan Free, NS `imani`/`lee.ns.cloudflare.com`, runbook suivi : `docs/runbook-dns-cloudflare.md`). L'apex `https://cyrillepierre.com` est proxifié par Cloudflare (SSL Full strict + Always Use HTTPS) et répond en 301 vers `www`, servi en direct par Heroku (`www` en DNS only). **DNSSEC actif depuis le 16/09/2026** (clé chez Cloudflare, DS Key Tag 2371 saisi chez Namecheap) et **DMARC `p=none`** géré par « DMARC Management » de Cloudflare, qui héberge lui-même l'adresse de rapport. Pas de CAA, à dessein (voir le runbook). ⚠️ Le transfert d'emails Namecheap (`eforward`) **ne fonctionne qu'avec ses propres serveurs de noms** : les MX recopiés en août étaient morts. Depuis le 16/09/2026, la réception passe par **Email Routing** de Cloudflare (gratuit) : MX `route1/2/3.mx.cloudflare.net`, SPF `include:_spf.mx.cloudflare.net`, DKIM `cf2024-1._domainkey`, et l'adresse `contact@cyrillepierre.com` redirigée vers la Gmail de Cyrille, catch-all sur *Drop*. L'application envoie toujours depuis Gmail ; Cyrille répond « en tant que » `contact@` depuis Gmail (SMTP Gmail), ce qui donne un **DMARC non aligné** (enveloppe `gmail.com`, pas de DKIM) — sans effet en `p=none`, mais `p=reject` est exclu tant qu'aucun relais ne signe DKIM pour le domaine. Piège de test : un mail envoyé depuis la Gmail vers `contact@` est dédupliqué par Gmail et n'apparaît pas en réception, Cloudflare envoie alors une notification « Missing email » qui n'est pas une erreur.

**Référencement & lisibilité par les assistants** : `/sitemap.xml` est **dynamique**
(`SitemapsController`) — les actus s'y ajoutent d'elles-mêmes à la publication, un fichier
statique aurait vieilli dès la première. `public/robots.txt` le déclare et laisse
volontairement passer les robots des assistants (l'objectif est d'être cité dans leurs
réponses) ; **ne pas y ajouter de groupe `User-agent:` nommé** — un groupe nommé remplace
entièrement le groupe `*` pour ce robot et lui rouvrirait `/studio/`.

Le balisage `schema.org` en JSON-LD (`ApplicationHelper#person_schema` /
`#professional_service_schema`, injecté dans le layout) est la seule chose du site qui dise à
une machine **qui** est Cyrille PIERRE, ce qu'il fait et où. Les actus portent en plus un
`BlogPosting`. ⚠️ Ces balises sont des `<script>` inline : elles **doivent** porter le nonce CSP
(`structured_data_tag` s'en charge), sinon la console se remplit d'erreurs de politique.

`ApplicationHelper::CANONICAL_HOST` fixe l'hôte des URL canoniques et du sitemap à `www` :
l'apex répond 301, déclarer l'apex reviendrait à annoncer des adresses qui redirigent. Chaque
page publique définit son `content_for :description` — auparavant les cinq pages de services
partageaient le même extrait dans les résultats de recherche. `test/controllers/seo_test.rb`
verrouille l'ensemble, y compris le fait que deux pages ne partagent pas une description.

**CSS**: sassc-rails pipeline — stylesheets live in `app/assets/stylesheets/`. Bootstrap variables/overrides go before `@import "bootstrap"`.

**Linting**: `.rubocop.yml` est autonome (il n'hérite **pas** de `rubocop-rails-omakase`, malgré la présence du gem) — d'où une configuration à la main avec beaucoup de cops désactivés. Max line length 120. `bin/rubocop` is the wrapper. Exclusions : `bin/`, `db/`, `config/`, `test/`, **`vendor/`** (indispensable : en CI les gems sont vendorées, et redéfinir `AllCops.Exclude` écrase la liste par défaut de RuboCop, qui linterait alors tout Rails). Les cops `Metrics/*` sont désactivés : les méthodes les plus longues construisent des prompts LLM en heredocs de ~100 lignes.

**Security CI steps** : `.github/workflows/ci.yml` rejoue sur chaque push et PR les étapes de `config/ci.rb` (RuboCop, Brakeman, bundler-audit, audit importmap, tests, seeds). Reproduire les échecs en local avec `CI=1 bin/rails test` (eager loading). La CI peut passer au rouge **sans qu'une ligne ait bougé** : `bundler-audit` télécharge la base d'avis à chaque run, et un avis publié dans la journée suffit (16/09/2026 : ReDoS `ruby_llm`, correctif seulement en 2.0.0.rc1). Quand l'avis ne s'applique pas ou que le correctif n'est pas raisonnable, l'ignorer dans `config/bundler-audit.yml` avec la justification **et** la condition de réexamen en commentaire — jamais une entrée nue.

⚠️ **Horloge figée dans les tests d'échéance LinkedIn** : `User#linkedin_days_remaining` compare
des **dates**, pas des instants. Les tests posaient une échéance « dans 2 heures », qui bascule au
lendemain dès 22 h à Paris : deux d'entre eux échouaient donc tous les soirs, en local comme en CI,
et passaient au vert le reste du temps — c'est la flakiness observée le 15/09/2026. `user_test.rb`
et `application_helper_test.rb` figent l'horloge à midi (`travel_to`). Tout nouveau test d'échéance
doit faire de même.

⚠️ **Lire le verdict, pas la présence d'un résumé** : chaîner les vérifications avant un commit
avec `;` laisse passer un échec, et `grep` sur la seule ligne « runs, assertions » la trouve même
quand elle annonce des échecs. Enchaîner avec `&&` et exiger la mention exacte
`0 failures, 0 errors` — sinon un commit part avec la suite rouge, ce qui est arrivé le 15/09/2026.

⚠️ **Piège Brakeman** : le binstub `bin/brakeman` généré par Rails ajoute `--ensure-latest`, qui fait sortir Brakeman en **code 5 dès qu'une version plus récente du gem est publiée**, sans aucun avertissement de sécurité. La CI utilise donc `bundle exec brakeman` — sinon elle passe au rouge un matin sans qu'une ligne de code ait bougé.

**Anti-spam du formulaire de contact** (24/09/2026, après un envoi « Sophia Harris » depuis mail.ru
le 19/09 sans un mot d'échange) : `ContactsController#create` refuse deux choses avant tout envoi.
Un champ leurre `contact_website` (`.cf-trap`, hors écran et hors tabulation, pas `type="hidden"`
que les robots respectent) rempli → redirection et message identiques à un envoi réel, sans mail
ni fiche : un robot n'a rien à apprendre. Un `contact_history` vide → retour sur le formulaire avec
une alerte qui donne l'adresse : un visiteur réel ne peut pas arriver là (le bouton reste désactivé
tant que l'assistant n'a pas résumé, et sans JavaScript la page donne l'adresse), mais s'il y
arrivait, pas de faux message de succès. Tout test qui poste sur `/contact` doit donc fournir un
historique.

**Rate limiting** : `rack-attack` (`config/initializers/rack_attack.rb`) protège les endpoints `/contact/chat`, `/contact/summarize`, `/contact/infer_company`, qui déclenchent chacun un appel Anthropic **payant** — c'est un garde-fou de facturation autant que de sécurité. En production le compteur s'appuie sur `Rails.cache` (solid_cache, qui gère bien `increment`).

**Livraison des emails** : Gmail laisse parfois la poignée de main SMTP en suspens. Le 10/09/2026,
la confirmation envoyée à une visiteuse a été perdue sur un `Net::ReadTimeout` dans `do_start`,
sans reprise — elle avait pourtant vu « votre demande a bien été envoyée ». `MailDeliveryJob`
(`config.action_mailer.delivery_job`, déclaré dans `config/application.rb` pour que les tests
couvrent la même classe) rejoue les erreurs **réseau** cinq fois, et **jamais** les erreurs
définitives (authentification, destinataire invalide) : les retenter ne ferait que retarder le
diagnostic. `smtp_settings` porte aussi `open_timeout`/`read_timeout` à 10 s — sans bornes,
`Net::SMTP` occupe un thread SolidQueue très longtemps avant d'abandonner.

C'est aussi ce qui justifie le pipeline prospect : ce jour-là le mail est parti à la poubelle,
la fiche est restée. Le mail est une **alerte**, jamais le stockage de la piste.

**Monitoring** : Sentry (`config/initializers/sentry.rb`) ne s'initialise **que** si `SENTRY_DSN` est présente — rien ne part depuis le développement, les tests ou la CI — et **jamais dans un processus `rails runner` ou `rails console`** (23/09/2026) : un dyno `heroku run` reçoit les mêmes variables que la production, et un script de vérification jetable qui lève une exception (`raise "repère introuvable"` le 17/09, un champ inexistant le 23/09) remontait comme un crash de production. Rails ne charge que la classe de la commande invoquée, sa présence dit dans quel processus on est ; `test/initializers/sentry_initializer_test.rb` le verrouille. `send_default_pii = false` (RGPD). Point de santé : `/up`.

**Content Security Policy** (`config/initializers/content_security_policy.rb`) : active, avec les seules origines réellement chargées (fonts.googleapis.com / fonts.gstatic.com pour les polices, esm.sh pour le paquet `marked` de l'importmap, res.cloudinary.com pour Active Storage).

⚠️ **Ne PAS revenir au nonce `request.session.id`** (la suggestion du template Rails) : aucune page publique n'écrit en session, donc `session.id` y vaut `nil`, le nonce sort **vide** (`'nonce-'`), et un nonce vide bloque toute balise inline — dont `<script type="importmap">`, ce qui tue Turbo, Stimulus et Bootstrap sur tout le site. Le nonce est donc aléatoire par réponse. Conséquence assumée : l'ETag change à chaque réponse, le cache conditionnel du HTML ne joue plus (coût faible, `must-revalidate` imposait déjà l'aller-retour). `test/controllers/security_headers_test.rb` verrouille tout ça, notamment le fait que la balise importmap porte bien le nonce.

La CSP est **levée sur la seule page `/cv`** (`content_security_policy false, only: :cv` dans `PagesController`) : page autonome dont le CSS/JS est inline avec des gestionnaires `onclick`, qu'un nonce ne peut pas couvrir, et qui n'affiche aucune donnée saisie par un visiteur.

**Couverture de tests** : SimpleCov écrit `coverage/index.html` à chaque `bin/rails test`. Environ **99 %** des lignes aujourd'hui (objectif 80 % atteint en août 2026 : WebMock coupe tout appel réseau réel — Anthropic, Cloudflare, LinkedIn, Cloudinary — et `Rack::Attack` est désactivé dans la suite sauf pour `test/integration/rate_limiting_test.rb` qui le réactive avec un compteur mémoire dédié). Le merge des workers parallèles est câblé dans `test_helper.rb` (`parallelize_setup`/`parallelize_teardown`), sans quoi seule la couverture du dernier worker serait rapportée.

**Auth & authorization**: Devise (`User` model, registrations disabled — comptes créés via `rails c`/seeds) + Pundit (`ApplicationPolicy`, `GenerationPolicy`). `User` a un `role` enum (`editor`/`admin`). `ApplicationController` inclut `Pundit::Authorization` et rescue `Pundit::NotAuthorizedError` en redirigeant avec une alerte. Un `after_action :verify_pundit_authorization` global garantit qu'aucune action du Studio ne passe sans contrôle : callback unique qui dispatche sur `action_name` (`verify_policy_scoped` pour `index`, `verify_authorized` sinon), **sans `only:`/`except:`** — la variante `except: :index` casse dès qu'un controller n'a pas d'action `index`, `raise_on_missing_callback_actions` étant actif en test. `skip_pundit?` limite la vérification aux controllers sous `studio/` (les pages publiques et Devise n'ont rien à autoriser).

⚠️ **Analyse Active Storage désactivée** (`config.active_storage.analyzers = []`) : Cloudinary
**réencode** les images au dépôt et rend un fichier différent de celui reçu — mesuré le 15/09/2026
sur un visuel généré, 662 017 octets envoyés contre 1 172 863 servis, checksums différents.
`ActiveStorage::AnalyzeJob` télécharge la pièce jointe, vérifie le checksum et lève donc
`ActiveStorage::IntegrityError` sur **chaque** visuel. Rien dans l'application n'utilise ces
métadonnées, ni variante ni dimension : l'analyse est coupée plutôt que de laisser une tâche
échouer à chaque image. À rouvrir si un jour une variante devient nécessaire — il faudra alors
regarder du côté de Cloudinary, pas d'Active Storage.

**Stockage (Active Storage)** : service `:cloudinary` en production (`config/environments/production.rb`) — le disque Heroku est éphémère, `:local` perdait les fichiers à chaque redéploiement/restart. Le gem officiel `cloudinary` fournit `ActiveStorage::Service::CloudinaryService` et lit `CLOUDINARY_URL` automatiquement (rien à dupliquer dans `config/storage.yml`, juste `service: Cloudinary`). En développement, `:cloudinary` si `CLOUDINARY_URL` est présente dans `.env`, sinon fallback `:local` ; `test` reste toujours sur `:local`/`Disk` (pas de dépendance réseau dans la suite).

**Mailer** : `config.action_mailer.default_url_options` doit utiliser `cyrillepierre.com` (pas `.fr`) en production — erreur déjà corrigée une fois, à ne pas réintroduire.

**Adresse de contact** : depuis le 16/09/2026 le site n'affiche que `contact@cyrillepierre.com`
(pied de page, contact, pages légales, CV, schema.org, mail de confirmation, messages de repli du
chatbot) et les mails partent avec cet expéditeur (`ApplicationMailer::SENDER`). Le SMTP reste le
compte Gmail : Gmail ne conserve cet expéditeur que parce que `contact@` est un alias vérifié du
compte — sinon il le réécrit en silence. Seule l'**alerte interne** de `ContactMailer#new_contact`
garde la boîte Gmail en destinataire (`INTERNAL_ALERT_TO`) : via l'alias elle repasserait par
Cloudflare et Gmail dédupliquerait un message qu'il a lui-même émis. `contact_mailer_test.rb` et
`seo_test.rb` verrouillent les deux.

**Chiffrement (Active Record Encryption)** : utilisé pour `User#linkedin_access_token`. Clés via ENV (`AR_ENCRYPTION_PRIMARY_KEY`/`AR_ENCRYPTION_DETERMINISTIC_KEY`/`AR_ENCRYPTION_KEY_DERIVATION_SALT`, générées une fois via `bin/rails db:encryption:init`), branchées dans `config/application.rb` — pas de `credentials.yml.enc`, comme tous les autres secrets de cette app.

## Studio (`/studio`, `app/controllers/studio/`, `app/models/generation.rb`)

Outil de génération de contenu par IA, réservé aux utilisateurs Devise authentifiés. Modèle `Generation` (`belongs_to :user`, `has_one_attached :source_file`, `has_one_attached :visual`).

**Types de contenu** (enum `kind`) : `linkedin_post`, `cover_letter`, `commercial_proposal`, `site_actu`, `article`, `executive_brief`. Les types "structurés" (lettre, proposition, note de diagnostic) utilisent un format de sortie en 4 sections marquées (`SECTION_MARKERS` : version finale / à personnaliser / à vérifier / version courte), parsées par `Generation#sections` ; les libellés viennent de `Generation#section_labels`, qui renomme la quatrième section « Lettre d'accompagnement » pour la note. `Generation#kind_name` donne le libellé français d'un type (`kind.humanize` affichait « Executive brief »).

**Note de diagnostic dirigeant (`executive_brief`)**, ajoutée le 17/09/2026 : le seul contenu du
Studio qui parte du chiffre. Source = le brief prospect (bouton « Rédiger une note de diagnostic »
sur la fiche, contexte seulement) et l'**analyse financière validée collée dans son propre champ**
(`Generation#financial_analysis`, bloc 6 du formulaire, dernier avant le bouton, visible pour ce
seul type) ; le prompt injecte le catalogue avec les vrais noms (document privé), le CV et
les articles publiés comme lectures complémentaires. ⚠️ Ce champ existe parce que la première
version demandait de coller l'analyse **à la suite du brief** : le 18/09/2026 la note 202 est
partie en mode signaux publics, avec 7 500 caractères d'analyse noyés dans le contexte. Un champ
vide dit « pas d'analyse », un champ rempli dit « seule source de chiffres » — rien à deviner.
Modifier ce champ sur une note existante affiche un rappel : le texte ne change qu'à la
régénération. **Deux modes**, choisis par `ContentGenerator#executive_brief_mode` sur
`financial_analysis.present?` : avec l'analyse (« MODE COMPTES »), elle est la seule source de chiffres, le brief ne sert qu'au contexte, et quand
les deux se contredisent une **règle de préséance** tranche sans rien demander : ce qui vient des
comptes (chiffre d'affaires, marges, dette, ratios, exercices) → l'analyse, vérifiée deux fois par
l'outil de Cyrille ; les faits de contexte que les comptes ne contiennent pas (date d'un
événement, produits, actionnaire, effectif) → le brief, qui les tient de sources publiques nommées.
Le modèle liste ce qu'il a tranché sous `DISCREPANCY_MARKER` et Ruby le verse en tête du journal.
⚠️ La première version **bloquait** la génération sur une contradiction : le 18/09/2026 elle a
arrêté la note 203 sur une date d'inauguration (analyse : novembre 2023, brief : novembre 2024,
d'après la presse) — une note n'a rien à attendre de Cyrille, c'est le principe même du chantier ;
sans analyse (« MODE SIGNAUX PUBLICS »), la note se construit sur ce que le brief montre (annonce,
article, comptes résumés) : deux constats au plus, section coût omise faute de chiffre, jusqu'à
sept questions.

⚠️ **Les chiffres se relisent en Ruby, pas à la main** (18/09/2026, demande de Cyrille : « la
rédaction doit sortir bonne du premier coup »). `FigureAudit` extrait chaque nombre de la note
(montants, pourcentages, années, mois datés, effectifs — toutes graphies : « €30.7m », « 30,7 M€ »,
« 30 729 278 € », « November 2023 » / « novembre 2023 ») et le cherche dans les sources (brief,
fichier joint, catalogue, CV, année courante) avec 3 % de tolérance relative, 0,45 point pour les
pourcentages, l'identité stricte pour les années et les dates. Seuls les chiffres absents repartent
au modèle (`FIGURE_CORRECTION_INSTRUCTIONS`) : corriger, retirer, ou garder avec une formule que
Ruby recalcule (`FigureAudit#supports?`, quatre opérations, opérandes obligatoirement sourcés — un
« 1 % » ou un « /12 » sont admis comme constantes). La passe reçoit pour chaque chiffre ses voisins
dans les sources (`FigureAudit#nearby`), candidats d'une recopie fausse. Ce qu'elle garde **sans
formule** passe par un dernier filet, phrase par phrase sur le modèle rapide
(`SENTENCE_REWRITE_INSTRUCTIONS`) : la phrase est réécrite sans le chiffre ou avec le voisin, et
Ruby ne la substitue que si elle ressort propre — ajouté parce qu'un « 71 % » gardé par la passe de
correction est resté dans la note 203 du 18/09/2026 alors que l'analyse disait 68,8 %. Ruby écrit
ensuite le journal dans la section `###A_VERIFIER###`, relabellisée **« Corrections automatiques »**
(« Corrigé ou retiré », « Corrigé par réécriture de la phrase », « Conservé, calcul vérifié »,
« Non résolu, à contrôler ») ; le modèle ne produit plus de liste à vérifier. Une fourchette ne porte son unité qu'une fois : dans « de 31,2 à 36,1 M€ », la
première borne prend l'unité de la seconde (`FigureAudit::RANGE_LINK`), sauf une année — lu nu, le 31,2 était
signalé et sa phrase réécrite, le chiffre d'affaires de départ disparaissait (simulation du 05/10/2026). Limite
connue : le catalogue et le CV comptent ~200 nombres, un chiffre inventé proche de l'un d'eux (« 250
K€ ») passe — l'audit attrape la recopie fausse et l'invention franche, pas la coïncidence. Un
brouillon sans marqueurs est stocké tel quel. Piège corrigé au passage : `FileTextExtractor` rend
désormais de l'UTF-8 (`download` renvoie des octets, et le premier accent d'une analyse cassait la
concaténation au prompt) et tronque à 40 000 caractères, pas 8 000 — une analyse complète en fait
9 000, sa conclusion partait sans un mot. ⚠️ **`ContentGenerator::NO_PRESCRIPTION_RULE`, le diagnostic sans l'ordonnance** :
la note nomme les symptômes, ce qu'ils coûtent, les questions à poser au site et les résultats
comparables de Cyrille, et **jamais le comment** — aucun plan d'action, aucune méthode avec son mode
d'emploi, aucun outil, aucun calendrier. Un dirigeant qui reçoit le plan essaie seul avec son équipe
et n'appelle jamais. C'est un garde-fou commercial, pas du style : toute réécriture du prompt doit
le garder, `content_generator_test.rb` le verrouille. Second cadrage verrouillé de la même façon,
**« montrer la sortie, pas la catastrophe »** : l'ouverture part de ce que l'entreprise a accompli
d'après ses comptes, chaque constat se referme sur ce qu'il rend possible, jamais d'alerte ni de
faillite, et aucune flatterie — un dirigeant qui lit ses pertes sous la plume d'un inconnu se braque
avant la deuxième page. La quatrième section est la lettre
d'accompagnement, qui nomme la source publique du signal (RGPD art. 14). Deux rendus : **`#pdf`** (`/studio/generations/:id/pdf`,
bouton « Télécharger le PDF ») génère un PDF A4 paginé côté serveur avec **Prawn**
(`ExecutiveBriefPdf`, même grammaire restreinte qu'`ArticleFormatter`, texte échappé avant toute
interprétation, polices DejaVu vendorées dans `vendor/fonts` parce que les polices intégrées de
Prawn ignorent « → », « × », « ≈ ») — ajouté le 17/09/2026 parce que l'impression navigateur ne
donnait qu'un long ruban sur téléphone ; et **`#document`** (`/document`, « Aperçu du document »),
page autonome sans layout, style inline autorisé par la CSP, aucun script, `noindex`. Les deux
répondent 404 pour tout autre type ou tant que rien n'est généré, et leurs politiques suivent
`show?`. Les tests relisent le PDF avec `pdf-reader` (taille A4, textes, numérotation). ⚠️ Le lien de
téléchargement porte `data-turbo="false"` : sinon Turbo intercepte le clic, attend une page HTML
qui n'arrive jamais et laisse sa barre de progression traîner en haut de l'écran alors que le
fichier est déjà là — vu sur téléphone le 17/09/2026. Même règle pour tout lien qui renvoie un fichier.
Lisibilité du PDF (demande de Cyrille du 17/09) : texte justifié, un seul passage en gras par
constat (le chiffre clé, imposé par le prompt), repères et puces dorés, liens cliquables en doré
sombre. Chaque réalisation citée renvoie à sa carte sur `/realisations` par une ancre
`#nXX` (`RealisationCatalog.anchor` / `.public_url`, `id` posé par le partiel `_card`, avec un
`scroll-margin-top` pour passer sous la barre fixe) ; les articles à leur adresse. Le prompt reçoit
la liste des adresses (`realisation_links`). Le document ne part qu'après lecture de la section
« Corrections automatiques » : une ligne « Non résolu » désigne un chiffre à contrôler avant envoi.

⚠ **Respect du lecteur et de ses équipes (`ContentGenerator::RESPECT_RULE`, règle de Cyrille du 22/10/2026, dans
`critical_writing_guidelines` donc dans TOUT ce que le Studio rédige)** : ne jamais écrire ni laisser entendre que le
lecteur, sa direction ou ses équipes ignorent leurs pertes, ne savent pas les expliquer ou ont renoncé — de
l'opérateur au board. Ils les connaissent ; ce qui leur manque, c'est le temps, la mesure en euros, le lien avec les
comptes et quelqu'un sur le terrain. Interdits : « sans que personne sache pourquoi », « personne ne sait où part la
marge », « des pertes qu'on a choisi de ne pas regarder ». Née de la relecture de l'elevator pitch (un dirigeant à qui
on dit cela répond qu'il connaît ses pertes mais ne peut pas les résoudre, et se braque). Vaut aussi pour les pages du
site, les pitchs et les mails écrits à la main. `content_generator_test.rb` vérifie que chaque type la reçoit.

**Proposition commerciale (`commercial_proposal`)**, refondue le 05/10/2026 sur l'offre arrêtée avec
Cyrille (document « Offre de conseil — des comptes au terrain ») et reprise le 21/10/2026 à l'aune de l'IA :
une **porte d'entrée payée dès la commande**, en trois formats — atelier de direction « assis / debout »
5 j / 7 000 € HT, express 8 j / 11 000 € HT sur **un seul atelier ou une seule ligne, jamais le site entier**
(décision du 06/10/2026, sinon un grand groupe le prendrait comme prix d'appel), complet 30 j / 33 000 € HT sur
le site entier, dont 40 % « à la remise de l'arbre des pertes » (plus de l'analyse financière, que l'IA produit
et qui se remet en ouverture) —, plan d'amélioration en tiroirs parmi seize leviers reliés chacun à une ligne
des comptes, **exécution en trois rythmes** (chantiers groupés au barème ou au forfait, un jour par semaine
4 700 € HT/mois, relais de direction 1 100 € HT/j — règle interne : un relais par an, quatre mois au plus),
outil de suivi conçu avec les équipes du client, sans abonnement. **Barème unique validé par Cyrille le 17/11/2026**,
le même dans ses fichiers de recherche d'emploi : 1 400 € HT/j jusqu'à 10 jours commandés (`DAILY_RATE`),
1 250 € de 11 à 29 (`MID_RATE`), 1 100 € à partir de 30 ou en temps partagé (`LONG_RATE`), `rate_for(days)`. Modèle :
SASU, 130 000 € HT de CA par an (5 500 € net par mois) sur ~120 jours facturés, par exemple quatre entreprises
à cinq jours par mois pendant six mois (33 000 € HT chacune). Plancher de négociation, jamais écrit dans une
proposition : 850 € HT par jour pour une transition à temps plein de quatre mois ou plus, ou via un intermédiaire ;
le prix ne baisse que contre du volume engagé. Rien de gratuit sauf la restitution à chaud après la première visite
(c'est le rôle de la note de diagnostic) : aucun diagnostic offert (17/11/2026). Tout cela vit
dans **`ConsultingOffer`** (`app/models/consulting_offer.rb`) et nulle part ailleurs. ⚠ **Les prix ne
passent jamais par un modèle** : le prompt les interdit, `ContentGenerator#append_conditions` écrit la
section « Conditions » sous le texte APRÈS la relecture orthographique, et la proposition est dans
`AUDITED_KINDS` — un prix ou un gain que le modèle écrirait malgré la consigne n'est dans aucune source,
FigureAudit le retire. ⚠ **Aucun gain promis, aucun « quick win »** : Cyrille n'en a aucun dans son
parcours et refuse de vendre du rêve ; le plan s'ouvre par « un premier chantier court », mesuré, sans
promesse. Le bloc 6 (analyse financière) sert aussi à la proposition. Sections : la proposition, points à
personnaliser, corrections automatiques, mail d'envoi. **PDF et aperçu** comme la note (`Generation#printable?`,
`PRINTABLE_KINDS`, même `ExecutiveBriefPdf`) : Cyrille veut la remettre en main propre. Les conditions se
placent avant « ## Pour démarrer » (`NEXT_STEP_HEADING`) — ajoutées en fin de texte, elles tombaient sous la
signature dans le PDF.

**Clause de moyens côté client (`ConsultingOffer::CLIENT_COMMITMENTS`, 28/10/2026)** : le forfait couvre un **livrable** que
Cyrille produit seul (arbre des pertes, carte assis / debout), jamais un **résultat**, qui dépend des équipes que le client
libère (chez EFESO, une fois sur trois, les ressources d'un chantier étaient annulées la veille et le forfait absorbait). Les
conditions demandent donc un référent, l'accès à l'atelier à toutes les équipes, les données sous cinq jours ouvrés, deux heures
par semaine avec le dirigeant, des membres de chantier nommés et des demi-journées bloquées quatre semaines à l'avance ; une
journée annulée à moins de deux jours ouvrés est due en entier, entre deux et cinq à moitié (barème des cabinets, qu'un DAF ne
discute pas). Le forfait par chantier se définit par « des jours planifiés avec les personnes nommées », plus jamais « avec son
objectif mesuré ». Principe : le paiement de Cyrille ne dépend jamais de l'effort du client. Depuis le 17/11/2026 la clause le dit en toutes lettres : **obligation de moyens**, et les décisions qui touchent le personnel du client (organisation, primes, consultation des représentants du personnel) et leur mise en œuvre restent au client, sans effet sur la facturation. Verrouillé par `consulting_offer_test.rb`.

**Un seul format dans la proposition (parade A, 06/10/2026)** : montrés côte à côte, l'express
servait de prix d'appel. Le modèle recommande un format, n'en mentionne pas d'autre, et l'indique sur une
ligne `ContentGenerator::FORMAT_MARKER` (`###FORMAT###` atelier|express|complet) que Ruby retire du texte
(`split_format`) avant d'appeler `ConsultingOffer.conditions_markdown(format)` : un seul format dans les
conditions, et la seule déduction qui suit ce format (l'atelier se déduit d'un diagnostic, l'express du
complet, rien après un complet). Marqueur absent → les trois formats, par sécurité.

**L'offre sur les pages publiques (chantier 8, 06/10/2026)** : `/expertise-operationnelle` porte trois sections
après la barre de résultats — « Des comptes au terrain » (démarche, diagnostic qui se vend seul, ICCF HEC),
« Lire les pertes au-delà de la matière » (les huit gaspillages **rendus depuis `ConsultingOffer::WASTES`**, seule
source) et « Un parcours en tiroirs ». ⚠ **Aucun prix sur le site** : ils n'appartiennent qu'à la proposition ;
`pages_controller_test.rb` échoue si « € HT » apparaît sur la page. Accroche de l'accueil (réécrite le 08/10/2026 pour passer partout — CDI, conseil, transition) : « Expert de la
performance dans les industries très réglementées — pharmaceutique, agroalimentaire, microélectronique — et les
ateliers manufacturiers, je pars des comptes pour retrouver, dans l'atelier, le résultat qu'ils laissent entrevoir »,
suivie de l'engagement en intrapreneur (« Salarié, consultant ou manager de transition… »). « les équipes », jamais
« vos équipes ». Retirés le même jour, parce
qu'ils contredisaient l'offre : « des résultats mesurables dès les premières semaines » (accueil), « à court
terme » (expertise), « je me déplace sur toute la France » (partiel `_zone` et description de la page
leadership — missions locales, retour chaque soir). Chiffres alignés sur le CV : CENEXI absentéisme 20 % → 10 %
(et non « −10 % »), STMicroelectronics sans effectif inventé, indépendant depuis sept. 2025.

⚠ Pour arrêter un serveur local lancé en arrière-plan, viser son PID (`lsof -ti :PORT`), jamais `pkill -f`
avec un motif : le motif correspond aussi à la commande qui le lance, et le terminal s'interrompt (06/10/2026).

**Outil de suivi des pertes (option de l'offre) : PAS dans ce dépôt, pas commencé.** Cadrage décidé le
06/10/2026 : vendu en option signée sur une maquette de démonstration (exemple fictif de la fromagerie : perte
saisie au poste → gaspillage TIMWOODS → indicateurs atelier → indicateurs dirigeant → euros au compte de
résultat), construite APRÈS la revue des 26 réalisations, qui dira quels gaspillages chaque mission a traités.
La V1 se conçoit avec le premier client ; maquette et V1 de démonstration tournent en local chez Cyrille, un
hébergement par client ne se décide qu'à l'usage réel. Ne pas l'ajouter au site sans demande explicite.

**Reprise de l'offre à l'aune de l'IA (21/10/2026, avant un pitch devant des camarades Gadz'Arts) — codée
le jour même dans `ConsultingOffer`, le prompt de la proposition et la carte « exécution » de la page expertise.** Grille : ce qui se fait assis (analyse financière, rédaction, exploitation de données,
formation Lean, benchmarks, suivi de projet) l'IA le fera chez le client → ne se vend plus comme valeur, se fait
quand même, avec l'IA, vite et sans le vendre comme des jours de conseil (jamais « je ne facture pas ça » : un logiciel qui embarquerait les méthodes de Cyrille resterait payant, 22/10/2026). Ce qui se vend : quatre méthodes (arbre des pertes
observé ; management de la performance ; chantiers GEMBA-PDCA avec opérateurs ; organisation du travail qui tient
socialement, méthode revendiquée). Conséquences dans `ConsultingOffer` : le jalon de 40 % du
complet devient « remise de l'arbre des pertes » (l'analyse financière n'est plus un livrable payé) ; exécution en
TROIS rythmes (chantiers groupés avec équipe pluridisciplinaire ; un jour par semaine sur six à douze mois ; relais
de direction, local) ; l'outil de suivi devient un accompagnement « je vous aide à le construire », plus un produit ;
barème du 17/11/2026 (voir « Proposition commerciale » plus haut ; il remplace le TJM unique de 1 400 € HT et le
modèle à 100 jours du 21/10). **Nouvelle porte d'entrée : l'atelier de direction « la carte assis / debout du site »,
5 jours à 1 400 € HT = 7 000 € HT** : avec le dirigeant et son comité, lister les tâches des fonctions support du
site (contrôle de gestion, méthodes, ordonnancement, qualité documentaire, RH admin), marquer ce que l'IA fera dans
les douze mois, et cartographier le redéploiement vers les pertes de l'atelier que personne ne traite (gaspillage
« compétences »). Méthodologie à développer par Cyrille lui-même, plus tard ; **il lui faut une application dédiée
pour paraître professionnel** (le retour sur investissement la justifiera vite) — décision du 21/10/2026 : ce sera
plus tard un **onglet spécifique du site avec accès personnalisé par client**, pas une page publique ; rien à
ajouter au site d'ici là, l'atelier ne vit que dans la proposition, le doc d'offre et le deck. Le pitch s'ouvre sur la thèse arrêtée le 22/10/2026, **« L'IA sur le terrain, pas à la place du
terrain »** (« terrain » est le mot de l'offre ; « atelier » et « au poste » pour les scènes concrètes ; « GEMBA »
seulement devant un public Lean, en apposition) (elle fait en une heure l'analyse qui prenait trois semaines au bureau, Cyrille l'emmène au poste ; ce
qu'elle ne fait pas : marcher jusqu'à la machine, voir la perte qu'aucun compteur ne mesure, faire bouger ceux qui
la produisent), puis suit confiance / urgence / aide. ⚠ Ne jamais écrire que l'IA est « le bureau loin du terrain » :
Cyrille l'embarque sur le terrain pour augmenter l'analyse ; le « bureau loin du terrain » désigne les fonctions
support que l'atelier de direction aide à réorganiser. Les prix ne se disent qu'au rendez-vous, jamais au téléphone
ni devant le réseau (22/10/2026). Document des pitchs (2 min / 10 min / 20 min, dry run, enquête) : Claude Docs
« Pitchs — des comptes au terrain ».

**Version Word (.docx)** de la note et de la proposition (06/10/2026, demande de Cyrille : corriger dans
Word puis faire lui-même le PDF) : bouton « Télécharger en Word », action `docx`, service **`GenerationDocx`**,
même grammaire que le PDF mais en vrais styles Word (Titre, Titre 1 à filet doré, Titre 2, listes à puces et
numérotées qui repartent à 1), langue `fr-FR` pour le correcteur, en-tête « CONFIDENTIEL » + date, pied de
page avec « page / total ». Écrit à la main avec `rubyzip` (déclarée dans le Gemfile : elle n'arrivait que via
Selenium, groupe test, donc absente en production). Corps en Cambria : les chiffres « à l'ancienne » de Georgia
descendaient sous la ligne. Espaces insécables entre milliers et devant €, %, K€, M€ (`NUMBER_SPACE`) : Word
coupait « 12 | 000 € HT ». **Vérifier un .docx avec le vrai Word** : Office est installé côté Windows ; un
script PowerShell (`Word.Application`, `Documents.Open`, `SaveAs2(…, 17)`) le convertit en PDF, lisible
ensuite — c'est ainsi qu'ont été vus la marge haute trop courte et les chiffres de Georgia. ⚠ **Mais le PC de
Cyrille a aussi Word 2007** (`Program Files (x86)\Microsoft Office\Office12`), qui s'ouvre au double-clic, alors
que l'automatisation COM lance Word 2016. Word 2016 tolère des réglages de paragraphe dans le désordre, Word
2007 déclare alors le fichier « corrompu » — c'est arrivé au premier essai le 06/10/2026. L'ordre de `w:pPr`
et `w:rPr` suit la norme (ECMA-376), et `generation_docx_test.rb` le vérifie : un passage Word 2016 sans erreur
ne prouve pas que le fichier s'ouvre chez Cyrille. La vraie cause du « fichier corrompu » était ailleurs : **rubyzip 3 écrit du Zip64
par défaut** (en-têtes « version 4.5 requise »), que Word 2007 ne lit pas. `config/initializers/rubyzip.rb`
pose `Zip.write_zip64_support = false` et un test vérifie la version 2.0 dans l'en-tête de l'archive. Pour
inspecter un .docx : `zipinfo -v fichier.docx` (version minimale requise, champs étendus).

**Les huit gaspillages (TIMWOODS), vocabulaire des pertes** (05/10/2026, demande de Cyrille) :
`ConsultingOffer::WASTES` porte ses définitions (transport, inventaire, mouvements, attente, surproduction,
sur-traitement — le surdosage en est un —, défauts, compétences) et chaque levier de `LEVERS` nomme les
gaspillages qui nourrissent typiquement sa ligne des comptes. `ContentGenerator#wastes_block` les injecte
dans la proposition ET dans la note de diagnostic : une perte n'est jamais seulement « de la matière tombée
par terre », une dérive des achats consommés peut être de la surproduction jetée, du surdosage, de la
non-qualité, des stocks périmés. Toujours en français, comme hypothèses ; dans la note, nommer un gaspillage
est un symptôme, pas une ordonnance (compatible avec `NO_PRESCRIPTION_RULE`). Le diagnostic range chaque
perte dans l'un des huit.

**Le discours, quatre questions** (chantier 5, 06/10/2026) : le premier message et la note de diagnostic
répondent, dans leurs phrases et sans les énoncer, à « pourquoi votre entreprise » (signal daté), « pourquoi
votre secteur » (réalisation comparable), « pourquoi maintenant, en euros » (un chiffre des comptes relié à sa
cause probable, jamais un chiffre venu d'ailleurs) et « **pourquoi vous** » — la ligne des comptes que porte le
destinataire d'après sa fonction (**`Interlocutors`**, `app/models/interlocutors.rb` : un DAF porte le BFR, un
directeur d'usine le coût de revient et les heures, un DRH l'intérim et l'absentéisme). C'était la pièce qui
manquait. `ContentGenerator#discourse_block` ; dans le message de 90 mots la question 3 cède la première,
dans la note la question 4 décide quel constat passe en premier, et la lettre d'accompagnement dit pourquoi
elle s'adresse à ce lecteur. Simulation du 06/10 (DAF fictif) : « Je vous écris à vous parce que … un poste
de production vacant finit dans vos lignes avant celles de l'atelier ».

⚠ **Simulation avant toute refonte de prompt** : la proposition a été générée en local sur une entreprise
fictive (`bin/rails runner` d'un script du scratchpad, `ContentGenerator.call`, ~3 min et quelques dizaines de
centimes sur Fable). La première version faisait 1 050 mots, inventait des étapes de fabrication, livrait le
protocole du premier chantier, laissait « [À vérifier avant envoi] » dans le texte, signait en minuscules ; la
seconde laissait transparaître une note interne (« qui hésite encore »). D'où les plafonds par section et les
interdits verrouillés par `content_generator_test.rb`. Piège : `critical_writing_guidelines` demande ailleurs
d'écrire « [À vérifier avant envoi] » — la consigne de la proposition l'interdit dans le texte final.

**Message de premier contact (`outreach_message`)**, ajouté le 22/09/2026 : trois à cinq phrases à un
décideur repéré par la veille, qui **nomment la source publique du signal avec sa date** (obligation
d'information du RGPD et crédibilité), citent UNE réalisation avec son chiffre exact, posent une
question, et ne vendent rien — il précède la note de diagnostic, comme pour Adragos. Sections :
message LinkedIn (90 mots), **note d'invitation** (`###NOTE_INVITATION###`, ajoutée le 23/09/2026 :
sans abonnement LinkedIn n'accepte que 200 caractères avec une demande de mise en relation, et c'est
souvent le seul canal — 356 caractères refusés ce jour-là ; `Generation::INVITATION_LIMIT`, le modèle
compte mal donc `ContentGenerator#fit_outreach` mesure en Ruby et fait raccourcir par le modèle
rapide deux fois au plus, la page affiche le compteur, en rouge au-delà ; depuis le 06/10/2026 le message
lui-même est tenu de la même façon à 90 mots, `Generation::MESSAGE_WORD_LIMIT`, compteur « n/90 mots » —
93 mots sur une simulation —, et la formule d'appel est « Bonjour Monsieur / Madame Nom », jamais le
prénom seul, « Bonjour Madame, Monsieur » sans nom), points à personnaliser,
« Corrections automatiques » (FigureAudit, via `Generation::AUDITED_KINDS`), variante email dont la
première ligne est « Objet : … » (`Generation#email_subject` / `#email_body`). Le marqueur
d'invitation est dans `SECTION_MARKERS` pour tous les types (ordre d'affichage et de `rebuild`), mais
seul le prompt du premier contact le demande. Une génération connaît désormais sa fiche
(`Generation#prospect`, champ caché posé par le pont depuis la fiche, vérifié dans le
`policy_scope` à la création — un identifiant deviné ne rattache pas un message à la fiche d'un
autre). Deux envois : **« Envoyer par email »** (`#send_email`, `OutreachMailer#first_contact`,
texte brut depuis contact@, `reply_to` contact@, pied de prospection B2B avec « répondez stop »,
visible seulement si la fiche a une adresse) et **« Marquer envoyé sur LinkedIn »** (`#mark_sent`,
aucune API de messagerie LinkedIn à ce niveau d'accès, le message se copie et part à la main). Les
deux appellent `Generation#mark_sent!`, qui date la génération et fait de la fiche le journal du
contact (`Prospect#log_first_contact!` : ligne datée dans les notes, `last_contact_at`, relance à
J+7). ⚠️ Un refus métier (pas d'adresse, pas de fiche) **redirige avec une alerte, ne lève pas**
`RecordNotFound` : une exception rendue par la page 404 court-circuite le middleware de session, et
la requête suivante du même test arrivait déconnectée (vu le 22/09/2026).

**Sources optionnelles** (texte collé, fichier `.txt`/`.md`/`.pdf` 10 Mo max via `FileTextExtractor`, ou URL via `UrlScraper`) — toutes facultatives : si aucune n'est fournie, l'IA génère un contenu générique à partir du profil de Cyrille (CV complet via `CvText`, qui rend `pages/cv` et en extrait le texte brut, + catalogue de réalisations `RealisationCatalog::ITEMS`, ~26 réalisations taggées, certaines avec un `semantic_scope` précisant pour quels sujets les utiliser/ne pas utiliser).

**Génération** : `ContentGenerator` (service) construit le prompt système (règles d'écriture anti-IA-générique + prompt spécifique au `kind`) et appelle le LLM via `RubyLLM`. Fournisseur unique depuis le 27/11/2026 : **l'API d'Anthropic en direct**, portée par le module **`Llm`** (`app/services/llm.rb` : clé `ANTHROPIC_API_KEY`, `DRAFT_MODEL` = Claude Fable 5.2, `FAST_MODEL` = Claude Haiku 5.5, `Llm.chat` / `Llm.ask`) — clé et modèles ne s'écrivent nulle part ailleurs, l'assistant de contact inclus. Cyrille a arrêté l'abonnement à la passerelle Mammouth.ai ce jour-là « pour tout centrer sur Claude » ; avant elle, GitHub Models (gratuit) avait expiré en août 2026. ⚠️ L'initialiseur RubyLLM lit `Llm` dans un `to_prepare` : un initialiseur s'exécute avant le chargement automatique de `app/`, sans ça la constante est inconnue au démarrage. Modèles au choix par génération (`Generation::LLM_MODELS`) : **Fable 5.2 (défaut, `Generation::DEFAULT_LLM_MODEL`)**, Opus 5.5, Sonnet 5.5, Haiku 5.5 — plus aucun modèle d'un autre éditeur, l'API ne les sert pas (un test le verrouille), et la migration du 27/11 a ramené les générations existantes sur cette liste (sinon elles échouaient à la validation d'inclusion à la première modification). La relecture orthographique, les raccourcissements, la réécriture de phrase de `FigureAudit`, le relevé de noms de `DecisionMakerFinder` et la scène des visuels tournent sur Haiku (`ContentGenerator::PROOFREADING_MODEL` = `Llm::FAST_MODEL`). Le chatbot du formulaire de contact (`ContactsController#request_llm`) appelle `/v1/messages` en HTTP direct, hors RubyLLM : un visiteur attend, il faut un seul essai borné à 45 s, sans reprise automatique. ⚠️ Trois réglages que `Llm.chat` pose pour chaque appel, verrouillés par `llm_test.rb` : **`MAX_OUTPUT_TOKENS` = 32 000** (RubyLLM retombe à 4 096 pour un modèle absent de son registre, réflexion comprise — une note sortirait coupée sans erreur) ; l'**effort `high`** en clair sur les modèles de brouillon (le défaut d'Opus 5.5 est un cran plus bas) ; et le **repli sur refus** (`fallbacks: "default"`, en-tête bêta `server-side-fallback-2026-07-01`) : un refus des filtres de sécurité arrive en HTTP 200 avec un texte vide, l'API rejoue alors la requête sur un autre modèle — Haiku refuse ce paramètre, il ne le reçoit pas. Un refus qui subsiste lève `Llm::Refused` au lieu d'enregistrer un brouillon vide. Ne jamais envoyer `temperature` ni `thinking: disabled` à Fable, Opus ou Sonnet : erreur 400.

**Réalisation verrouillée pour les posts sans source** : `Generation#assign_auto_realisation` (callback `before_save`, uniquement si `linkedin_post?` et aucune source) fixe `realisation_id` par rotation via `RealisationCatalog.pick_unused` (exclut les réalisations utilisées dans les 10 derniers posts de l'utilisateur). But : éviter que le LLM invente un sujet puis cherche après-coup une réalisation qui colle à peu près — la réalisation est choisie *avant* génération et son `semantic_scope` devient le cadre obligatoire du prompt (`ContentGenerator#locked_realisation_block`). Un sélecteur dans le formulaire (`_form.html.erb`, visible seulement pour `linkedin_post`) permet d'imposer une réalisation précise à la place de la rotation auto. Dès qu'une source/brief est fournie, ce verrouillage ne s'applique pas : le LLM garde le catalogue complet et choisit librement.

**Anonymisation des entreprises** : pour `linkedin_post` et `site_actu` (contenus publics), `ContentGenerator::ANONYMIZE_COMPANIES_RULE` interdit de citer le nom réel d'une entreprise/marque, et `anonymized_realisations_str`/`locked_realisation_block` décrivent les réalisations par secteur/taille (`scale`, `type_orga`) plutôt que par `context` (qui contient le nom). `cover_letter` et `commercial_proposal` gardent les vrais noms (CV et références clients = attendu et utile pour ces usages privés).

**Posts LinkedIn** :
- champ `orientation` (enum : `consultant`, `transition_management`, `cdi_search`) change le ton et l'appel à l'action.
- le prompt inclut les 5 derniers posts publiés/générés pour éviter de réutiliser la même réalisation ou accroche.
- canevas imposé (Hook / Contexte / Résultat / Ouverture), gras limité à 2 passages courts (jamais une phrase entière) et 3 à 5 emojis ciblés — règles renforcées plusieurs fois car les LLM respectent mal les contraintes de comptage strict, contrairement aux contraintes de présence/interdiction (anonymisation, structure) qui sont bien suivies.
- **Hashtags obligatoires** (12/10/2026, demande de Cyrille pour la visibilité) : exactement trois, en toute
  dernière ligne, pris dans un vocabulaire fermé (`ContentGenerator::LINKEDIN_HASHTAG_POOL`), toujours
  `#ExcellenceOpérationnelle` (`LINKEDIN_HASHTAG_FIXED`) plus deux selon le sujet et l'orientation. Avant, le
  prompt ne faisait que les tolérer (« 3 maximum ») et un post tiré d'un article les perdait derrière
  « l'adresse seule sur la dernière ligne » ; désormais les hashtags viennent **après** l'adresse. Filet Ruby
  (`ContentGenerator#ensure_hashtags`) : un post revenu sans aucun hashtag reçoit le trio de son orientation
  (`LINKEDIN_DEFAULT_HASHTAGS`) ; un post qui en porte déjà n'est jamais retouché. Les articles et brèves du
  site n'en reçoivent aucun, à dessein : un dièse sur une page web n'est lu par aucun moteur.
- `LinkedinTextFormatter` (`app/services/linkedin_text_formatter.rb`) convertit le `**gras** markdown` en vrais caractères Unicode gras à l'affichage/copie (LinkedIn ne rend pas le markdown) — gère aussi les lettres accentuées (décomposition NFD, base + accent). Les symboles type `%` n'ont pas d'équivalent gras en Unicode : limite inhérente, pas un bug.
- **Visuel généré par IA** : `VisualGenerator` (`app/services/visual_generator.rb`) produit une illustration **en deux temps** depuis le 27/11/2026 : Claude Haiku lit le brief (style, post, consigne, fiche verrouillée) et écrit la scène en anglais (`SCENE_INSTRUCTIONS`, 120 mots, qui répète la charte et les interdits mot pour mot — le modèle d'image ne reçoit que la scène, ce qui n'y est pas écrit n'existe pas), puis **Cloudflare Workers AI** la dessine (`CloudflareAi`, `app/services/cloudflare_ai.rb`, variables `CLOUDFLARE_ACCOUNT_ID` et `CLOUDFLARE_AI_TOKEN`, jeton limité à Workers AI, sans expiration). Anthropic n'a pas de modèle d'image et Cyrille voulait du gratuit. Un modèle de diffusion ne lit pas un post pour choisir quoi montrer, comme le faisaient les Gemini de la passerelle : d'où l'étape de scène. Charte inchangée (palette bleu marine/doré, jauge ou graphique rouge→vert comme métaphore de mesure, pictogrammes sans visage, aucun texte). Modèles (`Generation::IMAGE_MODELS`) : **FLUX.2 klein 9b par défaut** (tient le trait doré sur fond marine), FLUX.2 dev (plus détaillé, fond qui s'assombrit) ; FLUX.1 schnell essayé et écarté (aplats jaunes, personnages blancs pleins). Les FLUX.2 attendent un formulaire multipart et rendent du JPEG en base64. ⚠️ **Quota gratuit : trois ou quatre images par jour, pas des dizaines** — 10 000 « neurones » par jour, une image FLUX.2 en coûte de l'ordre de deux mille ; les six images d'essai du 27/11 l'ont vidé. Il repart à zéro à minuit UTC ; un dépassement est un refus (HTTP 429, `CloudflareAi::QuotaExceededError`), jamais une facture (pas de carte sur le compte). `VisualGenerator` pose alors `Generation#visual_error` (non persisté) et la page affiche la raison au lieu de « Visuel généré. », qui sortait auparavant même sur un échec. Repli payant si la qualité ou le quota ne suffisent plus : l'API Google en direct, environ 0,04 $ par image. Le prompt **adapte la scène au sujet réel** du post (production/usine si ça parle de machines, planning/calendrier si RH ou horaires, organigramme si management — jamais d'usine par défaut sous prétexte que c'est un post industriel). Quand une réalisation est verrouillée (voir ci-dessus), le prompt ajoute son texte complet et son `visual_hint` (description de l'illustration SVG existante pour cette réalisation sur `/realisations`, voir plus bas) pour que le visuel s'inspire du design du site ; sans réalisation verrouillée (l'IA a choisi librement le thème), aucune contrainte de design supplémentaire — liberté totale. Limite connue : malgré la consigne "no text", ces modèles ajoutent parfois du texte parasite/illisible dans l'image — pas de solution fiable trouvée, à régénérer si besoin. **Consigne pour le visuel** (21/10/2026, colonne `visual_brief`) : champ facultatif dans le formulaire « Régénérer le visuel » de la page du post ; `VisualGenerator#visual_brief_block` l'insère après le texte du post et AVANT la fiche verrouillée, en disant qu'elle prime sur le `visual_hint` — le hint décrit l'illustration du site pour la réalisation, pas l'idée du post : un post sur ce que l'IA remplace (le bureau) et ce qu'elle ne remplace pas (l'atelier), verrouillé sur la N°12, était revenu en image de l'application de la N°12. Un champ vide efface la consigne, un formulaire sans le champ la laisse intacte. Bouton "Générer/Régénérer le visuel" sur la page de détail, ou case "Générer aussi un visuel" sur le formulaire de création (texte puis image dans la même requête ; la barre de progression switch de texte après un délai fixe côté JS, faute de suivi temps réel — requête synchrone, pas de polling).
- **Édition manuelle** : titre (clic sur le `<h1>`) et texte généré (`output`) sont éditables en ligne sur la page de détail. Un seul `data-controller="studio-output-edit"` couvre toute la `.studio-card` (toolbar + contenu) — nécessaire pour que le bouton "Modifier le texte" dans la toolbar (desktop, entre Régénérer et Supprimer) et sa variante sous le texte (mobile, `.studio-edit-toolbar-btn`/`.studio-edit-mobile-btn` en CSS) partagent les mêmes targets `display`/`form`. PATCH sur l'action `update` existante.

⚠️ **`semantic_scope` et le Studio** : le catalogue porte, pour sept réalisations, un périmètre
qui dit explicitement à quels sujets elles ne s'appliquent **pas** (l'absentéisme n'est pas un
sujet de productivité, une restructuration n'est pas de l'animation d'équipe). `ContactsController`
l'a toujours transmis à son assistant ; `ContentGenerator` **jamais**, jusqu'au 11/09/2026 — d'où
des contenus qui rattachaient un chiffre au sujet voisin. Depuis le 16/09/2026 le catalogue
se rend lui-même vers les prompts, **`RealisationCatalog.to_prompt(style)`** (`:named` pour
lettres et propositions, `:anonymized` pour les contenus publics, `:detailed` pour l'assistant de
contact), et les trois formes portent le périmètre. Ne jamais recréer un rendu du catalogue à
côté : c'est précisément l'oubli qui a produit les contenus faux.

⚠️ **Résultats de site, non décomposables** : les +8 % de TRS (57 % → 65 %) et −30 % d'arrêts non
planifiés de la N°01 ne viennent d'aucun outil isolé. C'est un résultat de **site**, produit par le management
de la performance mené de front pendant deux ans (DDS coachée, animation hebdomadaire par unité, SMED, coaching
des managers), dont la contribution individuelle n'est pas isolable. ⚠ Jusqu'au 08/10/2026 le catalogue
attribuait à la N°01 une « fusion des silos Production / Maintenance / Process » : elle a eu lieu chez LIEBIG
(N°05), Cyrille n'avait pas la maintenance chez Yoplait. Vocabulaire de Cyrille (08/10/2026) : « +8 % de TRS »,
comme en atelier, où l'écart d'un TRS se dit en pourcent ; écrire « 57 % → 65 % » partout où il y a la place,
ce qui ôte toute lecture relative.
Le `semantic_scope` de la N°01 l'interdit explicitement, et le prompt article demande de le dire
plutôt que de l'attribuer : huit points de TRS, c'est énorme en industrie, et un directeur
industriel croit davantage celui qui reconnaît qu'aucun levier unique ne produit ça.
**Appliquer la même prudence à toute réalisation dont le chiffre agrège plusieurs chantiers.**

**Revue des 26 réalisations (à partir du 07/10/2026, dans l'ordre N°01 → N°26)** : chaque fiche est reprise avec
Cyrille selon huit questions fixes (contexte réel, point de départ chiffré, **gaspillages TIMWOODS traités**,
**chantiers menés et outils Lean** — souvent une dizaine —, résultats par chantier ou « résultat de site », ce qui
ne doit jamais lui être attribué, public / confidentiel, preuve). Les réponses vivent dans le document partagé
« Revue des réalisations » ; après chaque lot, le catalogue gagne des champs structurés (gaspillages en clés de
`ConsultingOffer::WASTES`, outils, chantiers, durée), exigés par un test pour les fiches revues, et le Studio, la
présentation de rendez-vous et la future maquette de l'outil de suivi s'en nourrissent. Points déjà relevés : N°02
« gains rapides dès les premières semaines » (contraire à « aucun gain promis »), N°15 (rôle chez ST), N°16 (OEE
Toolkit absent), bandeau « 1,7 M€ » de l'accueil. **Champs d'une fiche revue** : `reviewed_on`, `period`, `wastes` (clés
`ConsultingOffer::WASTES`), `workstreams` (chantiers réels) ; `RealisationCatalog.review_lines` les transmet aux
trois formes de prompt, `realisation_catalog_test.rb` les exige. Leçons de la N°01 (08/10/2026) : un quick win
suppose des chantiers Kaizen ou A3 avec des équipes **formées** (vécu chez LIEBIG et chez EFESO) ; ailleurs,
l'animation de la performance produit des résultats puissants et croissants **au-delà de trois mois** — jamais
« rapides ». Les jugements de Cyrille sur d'anciens collègues ne vont jamais dans le site. Aucune archive
2003-2020 (disque perdu en 2025) : la revue repose sur son témoignage. **N°02 revue le 08/10/2026** : l'ancienne fiche
inventait une collaboration avec McKinsey — Cyrille a mené seul un plan de **dix-huit mois** (la revue avait noté six mois,
corrigé par Cyrille le 17/11/2026 : dix-huit partout, site, CV et pitchs),
une dizaine de chantiers GEMBA-PDCA de 30 à 70 K€/an chacun, 450 K€/an sur 3,3 M€/an de pertes identifiées (la
moitié tenait à une technologie ancienne) ; premiers résultats « dès les premiers mois ». Ne jamais nommer les
fabricants d'équipements. Ce qu'il raconte des circonstances de son départ de CENEXI ne va jamais dans le site.

**Catalogue de réalisations = source unique** : depuis le 16/09/2026, la page `/realisations` est
rendue depuis `RealisationCatalog` — `PAGE_SECTIONS` donne les sections et l'ordre éditorial des
cartes, et chaque entrée porte un champ `page` (entreprise affichée, icône, description ou pivots,
et `title`/`result` seulement quand la formulation publique diffère de celle destinée au modèle).
L'illustration de chaque réalisation reste un SVG dessiné à la main, dans son propre partiel
`app/views/pages/realisations/_nXX.html.erb`, décrit par le `visual_hint` que `VisualGenerator`
transmet au modèle d'image. **Ajouter une réalisation = une entrée complète, une place dans
`PAGE_SECTIONS`, un partiel SVG et un `visual_hint`** — `realisation_catalog_test.rb` échoue s'il
en manque un, là où la règle n'était auparavant qu'orale et où la page et le catalogue décrivaient
les mêmes vingt-six missions dans deux sources indépendantes.

**Article de fond (`article`)** : format long ajouté pour le référencement et la citation par
les assistants — 800 à 1200 mots répondant à UNE question, à la première personne, structuré en
sections `## `. Le `site_actu` reste la brève de 100 à 200 mots ; les deux se publient sur
`/actus` (`Generation::PUBLISHABLE_KINDS`, scope `published_on_site`). Le prompt impose de
s'appuyer sur une réalisation réelle et chiffrée du catalogue : un article générique ne serait
ni classé ni cité, et exposerait Cyrille en relecture.

Le prompt compte **4 à 6 sections au total, coûts et section finale compris** — la formulation
précédente ne le disait pas et le modèle ouvrait une section par point, jusqu'à huit. La
vérification des liens vers les autres articles est formulée comme une obligation de relecture,
pas comme une permission : autorisé poliment, le modèle n'en plaçait aucun.

`ArticleFormatter` (`app/services/article_formatter.rb`) rend le markdown restreint (titres
`##`/`###`, paragraphes, listes, gras) — **pas de gem markdown à dessein** : le texte vient d'un
LLM et il est échappé AVANT toute transformation, donc aucune balise du modèle ne peut atteindre
la page. Un rendu markdown complet accepterait le HTML brut et rouvrirait cette porte.
`ArticleFormatter.plain_text` sert aux extraits et aux meta descriptions, sinon les `##` s'y
retrouvaient. La page de détail du Studio affiche un aperçu rendu et le nombre de mots : une
actu non publiée renvoie 404 sur `/actus`, il faudrait sinon publier pour relire la structure.

⚠️ **Icônes et manifeste PWA** : le manifeste est servi par **`PwaController#manifest`**, pas
depuis `public/`. Raison : `config.public_file_server.headers` pose `max-age=1 an` sur TOUT le
dossier `public/`, manifeste compris — un nom ou une icône corrigés n'atteignaient donc jamais un
téléphone ayant déjà installé le site. La route lui donne une heure de cache, et `seo_test.rb`
échoue si quelqu'un le remet dans `public/`. Corollaire : **les icônes portent un suffixe de
version** (`-v3`), puisqu'elles, elles restent dans `public/` avec le cache d'un an — changer leur
contenu sans changer leur nom ne sert à rien. Les adresses sans suffixe (`icon-192.png`,
`icon-512.png`) sont **conservées en doublon du contenu à jour** : des appareils gardent en cache,
pour un an, l'ancien manifeste statique qui les désignait, et un 404 leur donnerait une icône vide. Toutes les
icônes dérivent d'un seul maître, `public/images/logo-cp.png` (1024×1024) : `icon.png` (96),
`icon-192`, `icon-512` gardent les coins arrondis et la transparence ; `apple-touch-icon-v3` et
`icon-maskable-512` sont à **fond plein**, car iOS et Android appliquent leur propre masque et des
coins transparents y ressortiraient en noir. La version maskable est à taille RÉELLE (v4) : les lettres n'occupent
que 67 % de la largeur et tiennent donc dans la zone sûre de 80 %. La v3 les réduisait à 70 % « par
prudence » — après le masque d'Android, il n'en restait qu'un CP minuscule perdu dans un disque.
C'est l'icône masquable qu'Android choisit pour l'écran d'accueil, donc elle décide du rendu. `seo_test.rb` vérifie que chaque icône déclarée existe et
a réellement la taille annoncée — l'ancien manifeste en annonçait une de 512 qui en faisait 64.

**Titre affiché : « Manager industriel · Performance & Excellence opérationnelle »** (08/10/2026, Cyrille cherche aussi un CDI — entretien Sanofi Lyon le 09/10) : « Consultant & Manager de Transition » sur l'accueil, dans le titre Google, le schema.org (`jobTitle`, `disambiguatingDescription`), `SiteIdentity::DESCRIPTION`, le manifeste et le titre du CV se lisait comme un prestataire. Seule l'**identité** a changé : les pages d'offre (leadership, expertise), le Studio, la proposition et la veille gardent le vocabulaire du conseil et de la transition locale.

**Identité du site** : nom, hôte, description, email, téléphone, LinkedIn et Malt vivent dans
**`SiteIdentity`** (`app/services/site_identity.rb`) et nulle part ailleurs — balisage, pied de page,
mentions légales, mails et expéditeur les lisent là. Seule exception : la page CV, autonome et
calquée sur le PDF, garde ses coordonnées en dur. Les dates s'affichent via `fr_date` /
`fr_datetime` (`ApplicationHelper`), pas par un `strftime` dans la vue.

**Styles en ligne** : aucun `style="…"` dans les vues depuis le 16/09/2026. Les compositions qui
revenaient (icône / titre / texte d'une `glass-card`, étiquette `skill-cat-label`, les quatre
cartes de méthode via le partiel `pages/_method_steps`) ont leurs classes dans `_global.scss` et
`_service_page.scss`. Un nouveau style se pose dans la feuille, pas dans le gabarit.

**Balisage schema.org** : les trois constructeurs vivent dans `app/services/structured_data.rb`,
pas dans `ApplicationHelper` — sortis le 12/09/2026 parce que leur poids faisait dépasser
`Metrics/ModuleLength` dès la ligne suivante ajoutée. Le helper ré-expose `CANONICAL_HOST` et
`DEFAULT_DESCRIPTION` pour que gabarits et tests continuent de les nommer là.
`Person#disambiguatingDescription` est **volontaire** : un homonyme très référencé existe
(l'ambassadeur de France auprès de l'OCDE), et c'est la propriété que schema.org prévoit pour
distinguer deux entités de même nom. Ne pas la retirer, et ne jamais y nommer l'autre personne.

**Ancrage géographique** : une requête « métier + ville » cherche un professionnel situé quelque
part. Avant le 11/09/2026, « Lyon » n'apparaissait qu'**une fois** par page de service — celle du
pied de page — et la région nulle part : d'où une 8ᵉ page de résultats sur « consultant en
excellence opérationnelle lyon » alors que Google avait parfaitement compris le positionnement.
Le partiel `pages/_zone` énonce le périmètre sur les trois pages de services (les lieux cités sont
ceux de missions réelles, pas une liste de villes pour le moteur), les descriptions le reprennent,
et `professional_service_schema` déclare `areaServed` ville → région → pays plutôt qu'un simple
« France ». Le levier le plus fort reste hors du site : une **fiche d'établissement Google**, qui
n'existe pas encore.

**Profils extérieurs (`sameAs`)** : le `Person` déclare LinkedIn et le profil Malt
(`https://www.malt.fr/profile/cyrillepierre`, public depuis le 15/09/2026). C'est le seul signal
qui dise à un moteur que ces pages décrivent la même personne, et Malt est bien plus ancien et
mieux classé que le site. N'y déclarer qu'une adresse **publique et vérifiée** : un profil encore
en validation renvoie une page que Google ne lit pas. Les deux profils sont repris en pied de page,
mais **jamais dans la barre de navigation** : la valeur de Malt est entrante, et envoyer un visiteur
déjà sur le site vers une plateforme à commission lui fait quitter le formulaire de contact, donc
le pipeline prospect. `seo_test.rb` verrouille les deux adresses, dans le balisage et dans le pied
de page.

**Maillage interne** : `ContentGenerator::SITE_PAGES` liste les cinq pages de fond, cibles de lien
les plus stables (leur adresse ne bouge pas, contrairement à celle d'un article dépublié). Le bloc
est transmis aux prompts **article et brève** — une brève est une page comme une autre et doit mener
ailleurs. Les brèves sont offertes comme cibles mais signalées comme telles, pour que le modèle ne
renvoie pas vers trois lignes. Côté pages statiques, le partiel `pages/_related` pose trois liens
contextuels en bas de l'accueil et des quatre pages de fond : avant, elles n'offraient qu'un lien
vers le contact, donc un visiteur pas encore prêt à écrire n'avait nulle part où aller et les
moteurs voyaient quatre culs-de-sac. `pages_controller_test.rb` verrouille les cibles.

**Publication** : `site_actu` et `article` sont publiables (`publishable?`) — actions `publish`/`unpublish` passent `status` à `published`/`generated` et fixent `published_at`. Les actus publiées s'affichent sur `/actus` (`ActusController`).

⚠️ **Garde-fous anti-invention du prompt de contact** : la règle historique ne couvrait que les
chiffres (« ne jamais inventer ni extrapoler des chiffres »), pas les **capacités**. Le modèle
répondait donc à un visiteur voulant faire construire un assistant IA que « Cyrille accompagne
régulièrement la création d'outils digitaux intelligents » et qu'il « a conçu ce site internet »
— formule qui, juste après que le visiteur a décrit SON projet, lui fait croire que Cyrille l'a
déjà réalisé pour lui. Trois règles ajoutées : interdiction d'inventer une expérience, de
transformer un cas unique en pratique courante (le pluriel compte comme une affirmation), et
obligation de nommer explicitement `cyrillepierre.com` quand l'assistant se cite lui-même comme
preuve. Verrouillées par `contacts_controller_test.rb`. **Toute réécriture du prompt doit les
conserver** : ce sont des garde-fous de véracité, pas du style.

⚠️ **Tout appel du Studio passe en flux** (`Llm.ask`) : Fable réfléchit parfois plusieurs minutes avant son
premier mot, et une requête muette aussi longtemps finit coupée. Origine de la règle : la passerelle Mammouth
(quittée le 27/11/2026) était derrière Cloudflare, qui renvoyait « 524: A timeout occurred » après 100 s — le
18/09/2026 la régénération de la note 203 est morte à 125 s, **facturée** sans rien rendre. En direct chez
Anthropic la règle reste nécessaire : avec un plafond de 32 000 tokens, une réponse hors flux expire. Les tests
« every call streams » (`content_generator_test.rb`) et « ask streams » (`llm_test.rb`) la verrouillent. Une page
d'erreur HTML d'un intermédiaire est réduite à son `<title>` dans `output` (`error_summary`). Le modèle d'image
ne se diffuse pas (une vingtaine de secondes). Ordre de grandeur du coût sur Fable 5.2 (8 $ / 40 $ par million
de tokens) : moins d'un euro par note de diagnostic (21 000 tokens d'entrée, 15 000 en sortie, réflexion
comprise), autant si la passe de correction se déclenche ; un post LinkedIn, quelques centimes ; Haiku est
négligeable. Mesuré le 27/11/2026 : un post complet (Fable puis relecture Haiku) en 43 s.

⚠️ **Piège des tokens de réflexion (`ContactsController::LLM_MAX_TOKENS`)** : le modèle rapide raisonne avant
de répondre, et ses tokens de réflexion sont décomptés du **même budget** que la réponse visible. Avec
`max_tokens: 600` (réglage d'origine, sur Gemini), la réponse sortait **coupée en plein mot** — HTTP 200, aucune
erreur, aucune trace : la 3e question du chat et le résumé partaient tronqués par mail. Budget à 4 000. En repli,
`call_llm` détecte `stop_reason == "max_tokens"` et rejoue une fois avec `thinking: { type: "disabled" }`
(`NO_THINKING`), que Haiku accepte. Même piège côté Studio, traité par `Llm::MAX_OUTPUT_TOKENS`.

⚠️ **Ce que l'API d'Anthropic exige de la conversation du chat** (`ContactsController#llm_body`, 27/11/2026) :
nos consignes partent dans le champ `system`, jamais parmi les messages ; le premier message doit être de
l'utilisateur, or l'historique du navigateur s'ouvre sur la question de l'assistant → le signal `__START__` est
rejoué en tête ; un contenu vide est refusé → il tombe ; pas de `temperature` (Haiku la refuse). **Et tout rôle
venu du navigateur autre qu'« assistant » devient « user »** : l'API donne autorité à un message « system »
placé dans la conversation, un visiteur pourrait y glisser ses propres consignes. La première version triait
les messages par rôle et laissait passer exactement cela — c'est le test qui l'a attrapé. `infer_company`
extrait l'objet JSON de la réponse, le modèle l'entourant parfois d'une clôture de code.

**Fuseau horaire** : Paris (cf. commit "fuseau horaire Paris" du 18/06).

## Pages légales (`/mentions-legales`, `/politique-de-confidentialite`)

Deux pages publiques statiques (`PagesController#legal` / `#privacy`), liées depuis le pied de
page et depuis la mention RGPD du formulaire de contact. Ajoutées quand le site s'est mis à
**conserver** des prospects (voir ci-dessous) : informer devient obligatoire à partir de là.

L'éditeur est la **SAS Centaur Bike**, au capital de 10 000 €, siège 13 rue Villeneuve 69004
Lyon, SIRET 892 208 018 00010, RCS Lyon 892 208 018, TVA FR 52 892 208 018 — d'où les mentions
propres aux sociétés (capital social, RCS) que n'exigerait pas une entreprise individuelle.
Cyrille prévoit de changer de statut et de dénomination : ces valeurs sont à revoir ce jour-là,
dans `legal.html.erb` et dans `pages_controller_test.rb` qui les verrouille.

La classe `.legal-todo` (encadré orange pointillé, volontairement voyant) reste disponible pour
signaler une valeur légale en attente. Un test vérifie qu'il n'en reste aucune en ligne.

La politique de confidentialité annonce une conservation de **trois ans après le dernier
contact**, appliquée par `ProspectPurgeJob` (planifié dans `config/recurring.yml`, production
uniquement, tous les jours à 4h). Le seuil vit dans `Prospect::RETENTION` : le changer sans
corriger la page rendrait celle-ci fausse, et inversement. `test/jobs/recurring_schedule_test.rb`
vérifie que le YAML pointe toujours vers une classe existante — le job n'est appelé de nulle
part ailleurs, un renommage le désactiverait en silence. Solid Queue tourne dans Puma via
`SOLID_QUEUE_IN_PUMA` : sans cette variable sur Heroku, aucune tâche récurrente ne s'exécute.
Et elle avertit
que le contenu du chat part chez un prestataire LLM : à mettre à jour si le provider change
(aujourd'hui Anthropic, depuis le 27/11/2026 ; Cloudflare dessine en plus les illustrations), au même titre que la liste des sous-traitants (Heroku, Cloudflare,
Cloudinary, Sentry, Gmail, et depuis le 24/09/2026 Anthropic pour la routine de veille et Tavily
pour la recherche du décideur). Depuis le 24/09/2026 elle couvre aussi la **collecte indirecte**
(RGPD art. 14) : les entreprises et dirigeants repérés par la veille, leurs sources publiques,
l'information donnée au premier message avec son « répondez stop », et le même délai de trois ans
à compter du repérage — `ProspectPurgeJob` purge donc aussi les `VeilleSignal` de plus de
`Prospect::RETENTION`, la fiche issue d'un signal survivant (clé étrangère mise à nul).
`pages_controller_test.rb` verrouille les mots-clés de la section.

**Formulaire de création du Studio** (`_form.html.erb`) : l'ordre suit la pensée de celui qui remplit,
pas l'histoire du code — 1. type, 2. source, 3. précisions, 4. titre, 5. modèle IA. Il avait été bâti
pour le post LinkedIn et posait l'orientation et le modèle avant la source. Chaque champ ou aide
optionnel porte `data-kinds="a b"` et le contrôleur Stimulus `studio_generation_controller.js`
(`applyKind`) ne l'affiche que pour ces types : l'orientation pour post/actu/article, la réalisation et
le visuel pour le post, une aide de source par type, et le bloc 6 « Analyse financière » pour la
seule note de diagnostic (cible générique `kindField`, masquée côté serveur pour les autres types
afin d'éviter un clignotement). Un test verrouille l'ordre des six blocs. Les trois onglets de
source ne font que masquer les champs : texte collé et fichier joint partent ensemble.

## Veille de signaux d'affaires (routine cloud, hors du code du site)

Depuis le 17/09/2026, une **routine Claude planifiée** (cloud Anthropic, lundi 6 h Paris, connecteurs
Indeed et Gmail, environnement « Veille » à accès réseau personnalisé) cherche les entreprises
industrielles d'Auvergne-Rhône-Alpes qui montrent un besoin — postes de direction de production
ouverts depuis longtemps, presse, missions de cabinets — et envoie un condensé par mail. Elle **lit ce
dépôt** en lecture seule : `docs/cadrage-veille-prospects.md` (périmètre, grille de score, critère de
succès du test de deux semaines) et `app/models/realisation_catalog.rb` (réalisation comparable par
signal), plus le sitemap et les `/actus` publiés pour citer un article. Sa consigne est versionnée dans
`docs/routine-veille-prompt.md` — **modifier là, puis reporter dans la routine**, jamais l'inverse.
Rien ne tourne sur Heroku pour ça : la phase 2 (signaux → fiches `Prospect` créées par un job, valeur
`veille` dans l'enum `source`, actions « chercher les contacts » et « réécrire l'accroche ») se décide
au bilan du test, vers le 1er octobre 2026. Renommer ou déplacer le cadrage, le catalogue ou les
articles casse la routine en silence : elle le signalera dans son mail du lundi, pas avant.

**Phase 2, livrée le 22/09/2026 : les signaux entrent dans le Studio.** La routine dépose son lot
sur `POST /api/veille_signals` (`Api::VeilleSignalsController`, hérite d'`ActionController::API`
donc ni session ni CSRF ; jeton partagé `VEILLE_API_TOKEN` en en-tête `Authorization: Bearer`,
comparé en temps constant ; hors `studio/`, donc hors Pundit). Idempotent par
`(run_week, source_url)` — index unique — et un signal déjà tranché n'est jamais rouvert par un
renvoi. La page `/studio/veille` (`Studio::VeilleSignalsController`, admins seulement via
`VeilleSignalPolicy`, les éditeurs n'y voient rien) liste les signaux en attente, top 5 d'abord ;
**Retenir** appelle `VeilleSignal#keep!`, qui crée la fiche `Prospect` (source `veille`, statut
« à contacter », relance au jour ouvré suivant, notes = signal, source datée, lecture, comparable,
accroche, consigne d'interlocuteur) exactement comme Cyrille les saisissait à la main le 21/09 ;
**Écarter** garde le signal pour mémoire. Supprimer la fiche ne supprime pas le signal
(`on_delete: :nullify`).

**Mémoire de tri (`VeilleDecision`, 28/09/2026, demande de Cyrille)** : « Retenir » et « Écarter » sur
`/studio/veille`, et « Supprimer » sur une fiche, ouvrent une boîte de confirmation avec un champ
« Pourquoi ? » (partiel `studio/shared/_decision_dialog`, `<dialog>` natif piloté par
`decision_dialog_controller.js` : le bouton porte `data-url`/`data-method`/`data-title`, le formulaire
unique de la page se reconfigure à l'ouverture, la raison part en `params[:reason]`). Chaque décision
est une ligne de `veille_decisions` — entreprise, `company_key` (ce qui précède le premier tiret ou la
première parenthèse, en minuscules), type, décision, raison, liens facultatifs vers le signal, la fiche
et l'utilisateur — **indépendante** des signaux et des fiches : la raison survit à la suppression de ce
qu'elle jugeait (clés étrangères mises à nul). La migration a versé les signaux déjà tranchés, sans
raison. Trois usages : `/studio/veille` grise une entreprise déjà tranchée une autre semaine
(`VeilleSignal#previous_decision`, classe `veille-signal--seen`, note avec date, décision, fiche et
raison — Nicoll était ressorti en rang 3 le 28/09 alors que la fiche #44 existait depuis le 23), la
liste « Ta mémoire de tri » en bas de page permet de corriger une raison
(`Studio::VeilleDecisionsController#update`, admins), et **`GET /api/veille_memory`** (même jeton,
texte brut, `VeilleDecision.to_prompt`, 200 lignes au plus, suivi depuis le 05/10/2026 des fiches en
cours ouvertes ou en veille, `Prospect.pipeline_prompt`, sans nom d'interlocuteur ni notes — Hermès #39,
saisie à la main, était revenue en signal neuf) est lu par la routine **avant toute
recherche** (consigne v11 : entreprise déjà tranchée → jamais en top 5 sans nouveauté ; raison qui
ressemble à une règle → appliquée à toute la semaine et citée dans le mail). `ProspectPurgeJob` purge
les décisions au même délai, et la politique de confidentialité le dit. Premier usage le soir même :
les neuf raisons de Cyrille (« déçu de la qualité ») ont donné la **consigne v12** — listes blanches de
fonctions (jamais qualité ni HSE) et de secteurs (ceux du catalogue et leurs voisins, automobile
secondaire, plasturgie et chimie exclues), niveau du poste (bac+2 = pas un signal), périmètre réduit
de 20 % (40 km / 45 min, Bourgoin et Ambérieu sortent) et vérifié ou non classé, signaux de situation
devant les annonces. Le cadrage porte les mêmes tableaux. ⚠️ Dans une feuille Sass,
`min(32rem, calc(…))` est capté par la fonction `min` de Sass et casse la compilation : écrire
`width` + `max-width`. ⚠️ **Six semaines est un plancher pour les annonces**
(`VeilleSignal::VACANCY_FLOOR`, 23/09/2026) : une annonce plus jeune est un recrutement qui commence,
pas une usine sans pilote — le passage du 21/09 avait classé « Priorité 1 » une annonce de douze jours
(MAPEI), dont le DG aurait renvoyé vers les RH. La page grise ces annonces (`too_young?`), dit la date
à laquelle elles deviennent un signal (`signal_from`) et les range après les autres ; la consigne v9
de la routine tient une liste « à suivre » relue chaque lundi. Les signaux de presse, dirigeant,
comptes ne sont pas concernés. Le bouton « Veille (n) » du pipeline compte les signaux en attente. Le
jeton vit sur Heroku **et** dans les variables de l'environnement cloud « Veille » : l'un sans
l'autre, la routine reçoit 401 et le dit dans son mail, le condensé continue d'arriver. Consigne
**v10** (24/09/2026) : source F, les portefeuilles des fonds régionaux (Siparex et ses FRI, iXO,
Bpifrance) — une entrée récente au capital d'une usine du périmètre est un signal de type `fonds`
(`VeilleSignal::TYPES`), une participation qui porte un autre signal passe en tête ; les domaines
`www.siparex.com`, `www.ixope.fr`, `www.bpifrance.fr` sont à autoriser dans l'environnement.

Premier passage réel le 21/09/2026 (v5) : cinq signaux en 55 minutes, quatre retenus par Cyrille et
saisis à la main en fiches `Prospect` (#38 à #41, source `autre`, accroche dans les notes). Trois
limites d'API découvertes ce jour-là et inscrites dans la consigne v6 : le greffe de Bourg-en-Bresse
publie ses « Modifications diverses » au BODACC **par lots** (rien du 25/08 au 21/09), donc l'Ain se lit
sur 30 jours, pas 7 ; Géorisques **refuse tout rayon au-delà de 20 km**, d'où trois centres (Lyon,
Villefranche, Bourgoin) ; l'annuaire `recherche-entreprises` répond par des erreurs dès qu'on dépasse
une requête par seconde. Sur Indeed, « Vienne » seul renvoie la Vienne du Poitou : écrire « Vienne,
Isère ». Un condensé de test lancé un jeudi avait daté son objet du lundi **suivant** : la consigne
impose désormais le lundi précédent.

**Brief d'article du lundi (routine cloud « Brief article hebdo », `docs/routine-brief-article-prompt.md`)** :
chaque lundi 8 h, une seconde routine choisit LA réalisation non encore traitée dans un article et propose
un sujet. Depuis le 23/09/2026 elle dépose le brief sur `POST /api/article_briefs`
(`Api::ArticleBriefsController`, même jeton `VEILLE_API_TOKEN`, authentification partagée dans
`Api::TokenAuthentication`) : un `Generation` de type `article`, statut `draft`, `input_text` = le brief,
rattaché au **premier administrateur**, et le mail commence par l'adresse du brouillon — avant, le brief
ne vivait que dans le mail et Cyrille cherchait l'article sur le site. Idempotent par titre tant que le
brouillon est vide. Sur la page d'un brouillon sans texte, le bouton dit « Générer », pas « Régénérer ».
Elle tourne dans l'environnement « Veille » : l'environnement par défaut bloque tout réseau sortant, son
premier passage du 21/09 n'a rien pu lire.

## Pipeline commercial (`/studio/prospects`, `app/models/prospect.rb`)

**Le parcours d'un prospect depuis le 22/09/2026**, dans l'ordre où Cyrille le vit : la routine du
lundi dépose ses signaux → `/studio/veille` (Retenir = fiche remplie) → sur la fiche, « Chercher les
renseignements » (registres et presse, Ruby seul) et « Chercher le décideur » (web via Tavily, noms
vérifiés mot pour mot) → Cyrille confirme le nom sur LinkedIn et le saisit → « Rédiger un premier
message » (LinkedIn ou email, envoi journalisé, relance à J+7) → note de diagnostic en second contact
→ proposition. Chaque brique est documentée plus bas ; aucune n'écrit le nom du décideur ni un
email à la place de Cyrille, et aucune n'invente un chiffre ou un nom hors d'une source citée.

Colonne vertébrale du suivi commercial. Avant, l'assistant du formulaire de contact collectait
défi, secteur, effectif et résumé, puis tout partait dans un mail et n'existait plus nulle part :
aucun pipeline, aucune relance, aucun historique. `Prospect` persiste cette qualification.

- **Alimentation automatique** : `ContactsController#create` appelle `Prospect.record_contact_request`
  après l'envoi des mails. L'écriture est **rescue** volontairement : la demande du visiteur est déjà
  partie par mail, un échec d'écriture ne doit jamais lui afficher une erreur ni lui faire tout ressaisir.
  L'historique du chat (JSON) est converti en transcription lisible (`contact_history_text`).
- **Saisie manuelle** : pour les contacts du réseau (LinkedIn, Soce, Le Wagon, 60 000 rebonds),
  d'où l'enum `source`. Valeur `cabinet` (« Cabinet de transition », 24/09/2026) : huit fiches de cabinets
  à se faire référencer, **toutes supprimées par Cyrille le 29/09/2026** avec la même raison — les cabinets
  placent partout en France, hôtel la semaine, impossible avant 2033 (enfant en sixième). ⚠️ **La
  transition reste une offre, mais locale** : sur site à la journée, retour chaque soir, dans le périmètre
  de la veille ; c'est le déplacement qui est exclu, pas le métier. La tâche `prospects:cabinets` et
  `CabinetReferencing` ont été retirés ; `docs/cabinets-management-de-transition.md` reste, en veille. La
  routine (consigne v13) ne lit plus les cabinets et formule l'offre comme un « appui sur site depuis
  Lyon ».
- **`user` est optionnel** : les demandes venues du site n'ont pas d'utilisateur connecté au moment
  de leur création. `ProspectPolicy::Scope` les réserve donc aux admins ; un éditeur ne voit que ses
  propres saisies. `has_many :prospects, dependent: :nullify` sur `User` — une piste commerciale
  survit à la suppression d'un compte, contrairement aux générations.
- **Pipeline** : `status` (nouveau → à contacter → en discussion → proposition → gagné/perdu/veille),
  `next_action` + `next_action_on`. L'index remonte en tête les relances dues (`ouverts.en_retard`),
  c'est la première chose à voir le matin.
- **Pont vers le Studio** : `Prospect#brief_for_proposal` assemble le besoin déjà qualifié, et les
  boutons « Rédiger une proposition » / « Rédiger une note de diagnostic » ouvrent
  `new_studio_generation_path` avec `kind` et **`prospect_id`** ; `Studio::GenerationsController#new`
  reconstruit le brief et le titre côté serveur (fiche cherchée dans le `policy_scope`). ⚠️ Le brief
  passait d'abord dans l'adresse (`input_text`) : sur la première vraie fiche, 9 000 caractères de
  notes ont dépassé la taille d'URL acceptée par Heroku, erreur 400 le 17/09/2026 — et des données
  de prospect n'ont rien à faire dans des journaux d'accès. `title`/`input_text` restent acceptés
  pour les liens simples.
- **RGPD** : la mention du formulaire de contact précise désormais la conservation des données le
  temps du suivi. Les mentions légales et la politique de confidentialité existent depuis le 10/09/2026 (voir « Pages légales »).

- **Renseignements publics** (bouton « Chercher les renseignements » sur la fiche, 22/09/2026) :
  `ProspectEnricher` compose **en Ruby, sans modèle** un bloc daté à partir de l'annuaire officiel
  (`recherche-entreprises.api.gouv.fr` : identité, siège, tranche d'effectif, établissements,
  dernier exercice — un seul, donc pas de tendance —, représentants légaux **hors commissaires aux
  comptes**), du BODACC des douze derniers mois (`registre="SIREN"`) et des titres Google
  Actualités sur douze mois (titres seulement, à lire avant de citer). Le nom cherché est ce qui
  précède le premier tiret ou la première parenthèse du champ `company` (« MAPEI France — usine de
  Saint-Vulbas (01) » → « MAPEI France ») ; un `siren` déjà connu prime. Tâche de fond
  (`ProspectEnrichmentJob`, `enrichment_requested_at` puis `enriched_at`, échec écrit dans la
  fiche), résultat dans `Prospect#enrichment`, repris par `brief_for_proposal` donc par tout ce
  que le Studio rédige depuis la fiche. Ce que ces sources ne donnent **jamais** : le directeur du
  site — l'annuaire liste la holding ou le siège, LinkedIn n'a pas d'API de recherche de
  personnes. Géorisques a été écarté : son paramètre de nom d'établissement est ignoré par l'API.
  ⚠️ **Détrompeur en tête du bloc** (23/09/2026, demande de Cyrille : « il faut des détrompeurs de
  partout ») : l'annuaire décrit la SOCIÉTÉ, dont le siège est souvent ailleurs que l'usine visée
  (MAPEI : siège à Saint-Alban près de Toulouse, usine à Saint-Vulbas). La première ligne dit si la
  commune de la fiche est le siège, un établissement, ou inconnue de l'annuaire (SIREN à corriger).
  Piège : `matching_etablissements` ne contient que les établissements qui correspondent au
  **texte cherché** — une recherche par SIREN n'en ramène aucun. Le détrompeur refait donc une
  recherche « nom de société + commune ». Une commune double s'écrit « Villefranche-sur-Saône /
  Limas », l'une ou l'autre suffit. Un site racheté garde souvent sa raison sociale d'origine
  (l'usine « Medtronic » de Rillieux est MEDICREA INTERNATIONAL) : quand le détrompeur dit
  « inconnue de l'annuaire », chercher l'ancien nom et poser le SIREN. Les avis BODACC
  « Modifications diverses » affichent le texte de l'administration (« X n'est plus président, Y
  devient président ») : c'est souvent le décideur qui vient d'arriver.

- **Décideur du site** (bouton « Chercher le décideur », 22/09/2026) : aucun registre ne le donne,
  il se cherche sur le web. `DecisionMakerFinder` lance trois recherches **Tavily** (`Tavily.search`,
  clé `TAVILY_API_KEY`, la même que dans l'outil d'analyse financière, deux crédits par recherche
  « advanced » sur mille gratuits par mois, texte entier des pages via `include_raw_content`),
  fait relever les noms par le modèle rapide (JSON : nom, fonction, url, phrase exacte), puis
  **Ruby ne garde que les noms dont la phrase citée est mot pour mot dans la page citée** et qui
  la contiennent — même chaîne anti-invention que `FigureAudit` et que l'agent de notation de
  l'autre projet. Résultat daté dans `Prospect#contacts_research`, repris dans le brief « à
  confirmer », jamais dans le champ `name` : c'est Cyrille qui vérifie sur LinkedIn et remplit le
  nom (`Prospect::PLACEHOLDER_NAME` = « Décideur à identifier » n'est jamais transmis comme
  interlocuteur). Aucun email n'est deviné. Tâche `DecisionMakerSearchJob`, échec écrit dans la
  fiche. ⚠️ **Chaque nom sort avec la date de sa page** (23/09/2026) : la première version avait
  présenté comme directeur industriel de MAPEI France un homme parti en janvier 2017, sur un article
  Batiactu de 2015 cité sans date — Cyrille a perdu la vérification LinkedIn à le découvrir. Tavily
  ne date pas ses résultats en recherche générale (`published_date` absent) : le modèle relève la
  date de publication et **`PageDate`** (`app/services/page_date.rb`) ne la garde que si la page
  l'écrit sous une graphie courante (`24/11/2015`, « 24 novembre 2015 », ISO, anglais), avec
  l'adresse en repli (`/2022/01/05/`, `-21022024`) ; sinon la page est « non datée », ce qui
  s'affiche comme tel. La date appartient à la page, pas au nom. Une source de plus de deux ans
  (`STALE_AFTER`) sort du bloc « probables » vers « TROP ANCIENS » avec son âge ; les pages datées
  passent en tête, de la plus récente à la plus ancienne. Limite connue : un article dont la date
  n'est ni dans le texte ramené ni dans l'adresse (Le Moniteur sous paywall) reste non daté.

⚠️ **La génération tourne en tâche de fond** (`ContentGenerationJob`), pas dans la requête web.
Mesuré en production le 15/09/2026 : **27 s** pour un post LinkedIn tiré d'un article, alors
qu'Heroku coupe toute requête à **30 s** — le Studio rendait donc une page d'erreur `H12` sur les
contenus les plus longs, c'est-à-dire ceux qui comptent. `generating_since` porte l'état : posé par
le contrôleur **avant** d'enfiler la tâche (la page de destination doit déjà annoncer l'attente),
remis à nil par la tâche dans un `ensure` — sans quoi un échec laisserait la page en attente
éternelle. Au-delà de `Generation::GENERATION_TIMEOUT` (15 min depuis le 18/09/2026 : une note sur Fable
avec sa passe de correction a pris 8 min 28 s, et la page annonçait un échec pendant que la tâche
finissait) la page affiche un échec au lieu de continuer à se rafraîchir. La régénération **ne vide pas** le texte précédent : il reste lisible
pendant que le nouveau se prépare. Les tests qui attendent l'effet doivent envelopper la requête
dans `perform_enqueued_jobs`.

**Du site vers LinkedIn** : un `linkedin_post` peut porter un `source_article` (auto-référence sur
`generations`, article publié uniquement). Le bouton apparaît sur la page d'un **article publié** du
Studio. Deux conséquences dans le code : `assign_auto_realisation` se désactive — le post a déjà son
sujet, une réalisation tirée au sort le ferait parler d'autre chose — et `linkedin_source_article_block`
**lève explicitement** l'interdiction de pousser un lien, posée ailleurs dans le prompt et dans
`ORIENTATION_GUIDANCE`. C'est la seule situation où un post doit se terminer par une adresse. Le prompt
demande de bâtir le post sur UNE idée de l'article, pas de le résumer : un résumé complet supprime la
raison de cliquer. Depuis le 12/10/2026 l'adresse n'est plus la dernière ligne : les trois hashtags
obligatoires viennent après elle (voir « Hashtags obligatoires » plus haut).

## Publication directe sur LinkedIn (`LinkedinAuthController`, `LinkedinPublisher`)

OAuth2 (`LinkedinAuthController#connect`/`callback`/`disconnect`, hors namespace `studio`) : redirige vers LinkedIn, vérifie le `state` (anti-CSRF) au retour, échange le `code` puis appelle `/v2/userinfo` pour récupérer l'identité du membre. Stocke `linkedin_access_token` (chiffré), `linkedin_token_expires_at` (~60 jours, pas de refresh token simple pour ce niveau d'accès → reconnexion périodique), `linkedin_member_urn` sur `User`.

**redirect_uri** : LinkedIn compare l'adresse de retour au caractère près avec celles déclarées dans « Authorized redirect URLs » de l'app. Rails la fabrique depuis l'hôte de la requête (`linkedin_auth_callback_url`). Depuis la bascule Cloudflare du 09/08/2026, le 301 apex→`www` est rendu en bordure de Cloudflare : Heroku ne voit jamais l'hôte nu, l'adresse est donc toujours `https://www.cyrillepierre.com/auth/linkedin/callback`, la seule à déclarer. La consigne antérieure d'enregistrer aussi la variante sans `www` datait d'avant Cloudflare, quand une requête sur l'apex pouvait atteindre Rails — vérifié le 16/09/2026.

`LinkedinPublisher` (`app/services/linkedin_publisher.rb`) publie le texte (`LinkedinTextFormatter.call`, donc avec le gras Unicode comme dans l'aperçu) et le visuel attaché s'il y en a un, via `/rest/posts` + `/rest/images`. Points à surveiller :
- `LINKEDIN_VERSION` (header `LinkedIn-Version`, format YYYYMM) se périme après ~12 mois → erreur 426 "version not active". À rafraîchir au moins une fois par an.
- ⚠️ **Le champ `commentary` attend le « little text format »** : `( ) [ ] { } < > @ | ~ _ * \` y sont
  réservés. Non échappés, ils ne déclenchent **aucune erreur** — LinkedIn accepte la requête, publie
  le post, et jette silencieusement tout ce qui suit le premier d'entre eux. Un post du 15/09/2026
  s'est ainsi retrouvé coupé net sur une parenthèse ouvrante, avant son lien et sa question finale.
  `LinkedinPublisher#escape_little_text` s'en charge, et l'échappement vit dans le **publisher**, pas
  dans `LinkedinTextFormatter` : le formateur sert aussi l'aperçu du Studio, où des barres obliques
  n'auraient rien à faire. Le **dièse est volontairement exclu** de la liste — l'échapper ferait
  perdre le lien du hashtag, et comme le prompt les place en toute fin de post, le risque résiduel
  se limite aux hashtags eux-mêmes. Attention au piège `gsub` : la forme à bloc est obligatoire,
  une chaîne de remplacement interprétant `\\`.
- L'upload d'image (`PUT` vers l'`uploadUrl` retournée par `initializeUpload`) **exige** l'en-tête `Content-Type: application/octet-stream`, sinon 400 silencieux côté LinkedIn — la réponse du `PUT` doit être vérifiée explicitement (bug déjà rencontré : post créé en référençant une image jamais réellement envoyée, LinkedIn retire alors le post après coup).
- L'image uploadée est traitée de façon asynchrone (PROCESSING → AVAILABLE) — `wait_for_image_ready` poll brièvement `/rest/images/{id}`, avec repli sur une attente fixe si l'endpoint n'est pas accessible avec nos scopes (`w_member_social`/`openid`/`profile` ne donnent pas accès en lecture aux posts/images, juste en création).
- L'URN du post créé (header `x-restli-id` de la réponse) est stocké dans `linkedin_post_urn` → `Generation#linkedin_post_url` construit le permalien public (`https://www.linkedin.com/feed/update/{urn}/`), affiché comme lien "voir le post" après publication. Sans ça, aucun moyen de vérifier après coup qu'un post a bien été créé (pas de droit de lecture via l'API).

## Page CV (`app/views/pages/cv.html.erb`)

Page standalone — elle n'utilise **pas** le layout Rails (`layout false` dans le controller). Tout le CSS et le JS sont inline dans le fichier.

**Source de vérité** : `doc/content/CV_Cyrille_PIERRE_MAITRE.pdf`. Toute mise à jour du parcours
part de ce fichier, jamais de la page. `CvText` rend cette page et en extrait le texte pour
`ContentGenerator` : l'enrichir améliore donc aussi tous les contenus générés par le Studio.

⚠️ **La page est bornée à une feuille A4 et le dépassement est coupé SANS AVERTISSEMENT** :
`@media print` fixe `height: 1123px` + `overflow: hidden` sur `.page`, `.left` et `.right`. Un
paragraphe ajouté ne provoque aucune erreur, il disparaît simplement du PDF. Mesurer avant de
committer, en rendant la page et en lisant la hauteur réelle :

```bash
bin/rails runner "File.write('/mnt/c/Windows/Temp/cv.html', PagesController.render(:cv, layout: false))"
# puis, avec un script qui écrit page.getBoundingClientRect().height dans document.title :
"/mnt/c/Program Files/Google/Chrome/Application/chrome.exe" --headless=new --dump-dom file:///C:/Windows/Temp/cv.html
```

Au 15/09/2026 la page mesure **1109 px**, soit 14 px de marge. L'espacement des entrées
(`.exp-item`) est passé de 10 à 8 px pour loger la certification Green Belt : deux pixels repris
sur quatorze entrées rendent une ligne entière, ce qui vaut mieux qu'amputer une description. Vérifier aussi en anglais
(`applyLang('en')`) : les traductions remplacent le texte à la volée et peuvent être plus longues.

Fonctionnalités :
- **Mode papier** : toggle via classe `paper-mode` sur `<body>`. Bouton affiche "🖨 Version papier" / "🎨 Version couleur" (texte doré en mode actif). Le libellé s'adapte à la langue courante (`updatePaperBtn()`).
- **Bascule FR/EN** : `<select id="langSelect">` (même style `.print-quality` que le sélecteur de qualité) appelle `applyLang(lang)` — met à jour via `innerHTML` tous les éléments identifiés par `id` (`cv-exp-1-title`, `cv-comp-3-desc`, etc.) à partir de l'objet `TRANSLATIONS` (défini dans le second bloc `<script>`). Chaque élément traduisible porte un `id` préfixé `cv-`. Le `<html lang>` est aussi mis à jour.
- **URL params** : `?mode=papier` active le mode papier, `?lang=en` active l'anglais — les deux sont lus dans `DOMContentLoaded` (second bloc script). `shareCV` inclut les deux params si actifs.
- **Bouton Partager** : utilise `navigator.share` (Web Share API, natif mobile) avec fallback `navigator.clipboard`. Feedback "✓ Lien copié !" / "✓ Link copied!" selon la langue. L'URL partagée inclut `?mode=papier` et/ou `?lang=en` si actifs.
- **Impression** : `@media print` force les dimensions A4 exactes (794×1123 px). Le bouton "⎙ Imprimer" appelle `window.print()`. Un sélecteur "Qualité d'impression" (Standard/Compacte) permute la photo entre `/images/cyrille.jpg` et `/images/cyrille-print-compact.jpg` juste avant l'impression (`beforeprint`/`afterprint`) pour garder le PDF généré sous 2 Mo.
- **Scaling mobile** : JS transform `scale()` sur `.page` pour les viewports < 830 px. Annulé avant impression (`beforeprint`) et restauré après (`afterprint`).
- **Couleurs** : fond sombre `#1a2332`, accent doré `#c9a961`. Les boutons de la barre utilisent ces deux couleurs.

## UI

**`<select>` sombres** : `.cf-input option` (`app/assets/stylesheets/pages/_contact.scss`) force un fond sombre opaque sur les `<option>` : le champ `<select>` a un fond quasi-transparent qui passe bien à l'écran, mais certains navigateurs rendent le menu déroulant natif avec un fond clair par défaut tout en gardant notre texte clair hérité — illisible sans ce correctif.

⚠️ **`.reveal` cache le contenu tant que le JavaScript n'a pas tourné** : la classe part à
`opacity: 0` et n'est révélée que par `reveal_controller.js` via un `IntersectionObserver`. Elle
porte l'essentiel du contenu de l'accueil, des trois pages de fond, des réalisations et des deux
partiels `_zone`/`_related`. Si Stimulus ne démarre pas — régression CSP, importmap cassée — ces
pages s'affichent **vides** alors que le HTML est complet. Deux filets depuis le 15/09/2026 : un
`<noscript>` dans le layout (`style-src` autorise l'inline, pas besoin de nonce) et une règle
`prefers-reduced-motion: reduce`. Ne jamais poser `.reveal` sur un bloc sans vérifier que l'un des
deux le rattrape. C'est le même piège que le pied de page ci-dessous : le balisage est là, les
tests le voient, et pourtant l'écran est vide.

⚠️ **Pied de page réduit au-dessus de 992 px, jamais supprimé** : sur grand écran la pagination
de section fait office de fin de page, donc `_footer.scss` masque les trois colonnes et ne garde
que la ligne basse. De mai à septembre 2026 il masquait le pied **entier** : les mentions légales
et la politique de confidentialité, ajoutées entre-temps, n'étaient alors atteignables à la souris
sur **aucune** page de bureau, ce qu'exige pourtant la loi. Les profils extérieurs (LinkedIn, Malt)
sont repris dans cette ligne via `.footer-copy-profiles`, faute de colonne pour les porter — et
ce `<span>` est masqué **sous** 992 px, sinon le mobile les afficherait deux fois, la colonne de
droite les portant déjà.
Corollaire : `pages_controller_test.rb` vérifie la **présence du balisage**, pas sa visibilité —
aucun test Rails ne voit le CSS, c'est pourquoi la régression a tenu quatre mois. Toute règle qui
masque une partie du pied se vérifie donc à l'œil, dans un navigateur large.
Piège de cascade au passage : `.footer-copy-profiles` est déclaré masqué **avant** la media query,
les deux sélecteurs ayant la même spécificité, c'est l'ordre qui tranche.

**Carte de visite à faire scanner (27/11/2026, demande de Cyrille pour le réseautage)** : sur téléphone et
tablette (sous 992 px, `.card-share` masqué au-delà par `_home.scss`), l'accueil porte un bouton « Ma carte de
visite » sous le titre, qui ouvre un `<dialog>` blanc avec un QR code (`card_dialog_controller.js`, partiel
`pages/_business_card`). **Le QR contient la fiche de contact elle-même** (vCard 3.0, `BusinessCard.vcard`,
tout tiré de `SiteIdentity`), pas une adresse : l'appareil photo de l'interlocuteur propose « Ajouter le
contact » sans réseau ni application. ⚠ Chaque caractère ajouté resserre les carrés : pas de photo, pas de
note, un test plafonne la fiche à 320 octets. Sombre sur blanc avec sa marge — un QR clair sur fond sombre
n'est pas lu par tous les téléphones. `BusinessCard.qr_svg` (gem `rqrcode`, SVG en ligne, calculé une fois).
**`/#carte` ouvre la carte d'emblée** : c'est l'adresse à poser en raccourci sur l'écran d'accueil du
téléphone. `/carte.vcf` sert la même fiche en fichier (lien « Recevoir le fichier », `data-turbo="false"`).
Vérifié en décodant le QR avec OpenCV (accents intacts) ; aucun test Rails ne voit le CSS, la visibilité du
bouton se contrôle à l'œil.

⚠ **Un redémarrage des dynos tue une génération en cours** (27/11/2026) : `heroku config:set` / `config:unset`
et tout déploiement redémarrent l'application ; la tâche `ContentGenerationJob` en vol meurt
(`SolidQueue::Processes::ProcessExitError`), son `ensure` ne s'exécute pas, et la page reste en attente jusqu'à
`GENERATION_TIMEOUT` (15 min) sans que rien ne s'écrive. C'est arrivé à la génération 430, lancée par Cyrille
trois secondes avant un `config:unset`. Avant de déployer ou de toucher une variable, vérifier qu'aucune tâche
de génération n'est en cours (`SolidQueue::Job.where(class_name: "ContentGenerationJob", finished_at: nil)`).

⚠ **Erreur mémoire R14 sur le dyno web — diagnostiquée le 27/11/2026, correction à faire le lundi 30/11/2026
(décision de Cyrille : « pas maintenant mais lundi »).** Heroku journalise `Error R14 (Memory quota exceeded)`
toutes les 22 secondes, dès deux minutes après un redémarrage : ce n'est pas une fuite, c'est structurel. Le
dyno Eco a 512 Mo ; un processus Rails démarré en production en occupe 184 à 202 (mesuré sur un dyno jetable,
YJIT actif, `MALLOC_ARENA_MAX=2`) ; et `plugin :solid_queue` lance Solid Queue **en fork**, soit Puma plus
superviseur, exécuteur, répartiteur et planificateur. R14 ne coupe rien (débordement sur disque, ralentissement) ;
le risque est R15 au double de la limite, qui tue le dyno et la génération en cours. **Correction retenue** : une
ligne dans `config/puma.rb`, `solid_queue_mode :async` (Solid Queue 1.4.0 le sait), qui fait tourner les tâches
en fils d'exécution dans le processus Puma. Contrepartie acceptée à ce volume : une tâche qui plante gravement
peut emporter le serveur web. Écarté : un dyno à 1 Go (Standard-2X, ~50 $ par mois ; les offres en dessous
restent à 512 Mo). **Non mesuré** : la consommation réelle du dyno et depuis quand l'erreur dure — activer
`heroku labs:enable log-runtime-metrics` (redémarre la production) au moment du déploiement pour comparer avant
et après, et tester en local avec une vraie tâche avant de pousser. Ces deux actions sur la production demandent
l'accord explicite de Cyrille.

**Flash messages** : `data-controller="flash"` (`app/javascript/controllers/flash_controller.js`) sur `.alert-flash-notice`/`.alert-flash-alert` (`app/views/layouts/application.html.erb`) — disparition automatique après 4s (`durationValue`), avant ça le message restait affiché jusqu'à la prochaine navigation.

**Studio mobile** (`app/assets/stylesheets/pages/_studio.scss`, breakpoint `680px`) : boutons/formulaires en pleine largeur et empilés en colonne sous 680px (`.studio-actions`, `.studio-list-item`, `.studio-regenerate-form`...) — les badges et boutons ont des tailles très différentes par nature (pastille vs bouton plein), les mélanger dans une même ligne sur petit écran donnait un rendu incohérent.

⚠️ **`studio-btn-danger` et `studio-btn-success` sont des modificateurs, pas des boutons** :
ils ne posent qu'une couleur de texte et de bordure, et doivent toujours accompagner la classe de
base `btn-cp-outline` (`components/_global.scss`), qui porte la forme, les marges et le rayon.
Employé seul sur le bouton Supprimer d'un prospect, le modificateur donnait un lien nu au milieu de
deux boutons dessinés — sans aucune erreur, le CSS s'appliquant parfaitement. Le test du contrôleur
verrouille la paire de classes.

**Partiels du Studio** (`app/views/studio/shared/`) : `_progress_overlay` (voile d'attente des
formulaires longs, avec `text_target: true` quand le contrôleur Stimulus doit changer le message)
et `_copy_button` (`light: true` sur fond clair). La page de détail les rendait quatre et trois
fois en dur avant le 16/09/2026.

**Mails** : les deux gabarits de `ContactMailer` ne contiennent que leur contenu ; la feuille de
style commune vit dans `layouts/mailer.html.erb`. Avant, chacun était un document HTML complet
que le layout, vide, enveloppait dans un second `<html>`.

**Bouton Copier** : icône seule (`fa-regular fa-copy`, classe `.studio-icon-btn`) superposée en haut à droite de la zone de texte concernée (`.studio-icon-btn--overlay`, le conteneur passe en `position: relative` via `.studio-output-box` ou `.studio-linkedin-preview`) plutôt qu'un bouton texte séparé en dessous — variante `--light` pour la carte blanche de l'aperçu LinkedIn. `studio_clipboard_controller.js` utilise `innerHTML` (pas `textContent`) pour le feedback "✓ copié", sinon l'icône `<i>` est détruite au moment de la restauration.
