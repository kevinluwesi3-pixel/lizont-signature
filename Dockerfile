# DocuSeal de Lizont (#993) : l'image officielle, version figée, plus deux fichiers à nous.
#   - Api::LizontTemplatesController : POST /api/lizont/templates crée un modèle depuis un PDF (en base64) avec le jeton
#     d'API, ce que l'édition libre ne permet que par l'interface ;
#   - zz_lizont.rb : la route, puis au démarrage le jeton d'API de l'administrateur et le webhook vers Lizont, tirés des
#     variables LIZONT_API_TOKEN et LIZONT_WEBHOOK_URL (rien n'est écrit si elles manquent).
# Railway construit ce dossier (racine du service : infra/docuseal). Monter de version = changer la balise ci-dessous,
# jamais « latest » (une base migrée ne redescend pas).
# #1010 (page du signataire refaite, 06/12) : le formulaire de signature est un composant Vue COMPILÉ dans l'image
# (public/packs). Pour changer sa structure (fenêtre de signature, panneau du bas), on recompile les sources 3.4.1 avec
# nos versions des composants de src/ (liste exacte = ce dossier, publiée dans lizont-signature), puis on ne recopie
# QUE les paquets compilés dans l'image officielle : le moteur Ruby (soumission, champs, validation, audit) ne change pas.
FROM ruby:4.0.10-alpine AS packs
ENV RAILS_ENV=production NODE_ENV=production
WORKDIR /app
RUN apk add --no-cache nodejs yarn git build-base wget && gem install shakapacker -v 9.7.0
RUN wget -q -O /tmp/ds.tar.gz https://github.com/docusealco/docuseal/archive/refs/tags/3.4.1.tar.gz && \
    echo "5b1341fb71a8ad0b0f29df3a60f8b9c9ec893cd283e1ad5b3495ec46c766d4a7  /tmp/ds.tar.gz" | sha256sum -c - && \
    tar -xzf /tmp/ds.tar.gz -C /app --strip-components=1 && rm /tmp/ds.tar.gz
RUN yarn install --frozen-lockfile --network-timeout 1000000
COPY src/ /app/
# Nos vues aussi : Tailwind y lit les classes à garder dans le paquet compilé.
COPY app/views/ /app/app/views/
RUN echo "gem 'shakapacker'" > Gemfile && ./bin/shakapacker

FROM docuseal/docuseal:3.4.1

# DATABASE_URL vient de Railway à l'exécution (variable du service, liée à Postgres) : rien de figé dans l'image.

COPY app/controllers/api/lizont_templates_controller.rb /app/app/controllers/api/lizont_templates_controller.rb
# #1222, #1229 : la délégation tranchée par Kevin et le retrait d'un membre d'un groupe (API), puis « Ce n'est pas moi
# qui signe » depuis la page du signataire.
COPY app/controllers/api/lizont_submitters_controller.rb /app/app/controllers/api/lizont_submitters_controller.rb
COPY app/controllers/lizont_delegations_controller.rb /app/app/controllers/lizont_delegations_controller.rb
COPY config/initializers/zz_lizont.rb /app/config/initializers/zz_lizont.rb
# #1316 : la version des styles et scripts de public/lizont tirée de leur contenu (LizontAssets.path).
COPY config/initializers/zz_lizont_assets.rb /app/config/initializers/zz_lizont_assets.rb
# #1224 : les champs calculés. Le moteur ouvert les pose à 0 dans le PDF signé ; notre initialiseur les calcule
# (grammaire fermée : nombres, + - * /, parenthèses ; jamais un eval). Les conditions, elles, sont déjà dans le moteur.
COPY config/initializers/zz_lizont_formulas.rb /app/config/initializers/zz_lizont_formulas.rb
# #1312 : le cadre de Lizont autour de chaque signature du PDF signé (nom, date, identifiant court, code QR vers
# lizont.com/verifier, jamais d'e-mail), posé avant la signature numérique ; la ligne native (avec l'e-mail) éteinte.
COPY config/initializers/zz_lizont_frame.rb /app/config/initializers/zz_lizont_frame.rb
# #1218 : le niveau « Renforcé » : la page demande un code reçu par e-mail (envoyé et jugé par Lizont) avant le document ;
# le laissez-passer de la signature en personne ; le code natif de DocuSeal fermé.
COPY config/initializers/zz_lizont_identity.rb /app/config/initializers/zz_lizont_identity.rb
COPY app/controllers/lizont_identity_controller.rb /app/app/controllers/lizont_identity_controller.rb

# Les pages du signataire dessinées par Lizont (#1005) : nos vues remplacent celles de l'image au même chemin (copies
# de la 3.4.1 : à relire à chaque montée de version) ; la
# mention d'origine de DocuSeal reste en petit en pied de page (LICENSE_ADDITIONAL_TERMS, AGPL v3 section 7(b)).
COPY app/views/layouts/form.html.erb /app/app/views/layouts/form.html.erb
COPY app/views/shared/_meta.html.erb /app/app/views/shared/_meta.html.erb
COPY app/views/shared/_html_title.html.erb /app/app/views/shared/_html_title.html.erb
COPY app/views/shared/_attribution.html.erb /app/app/views/shared/_attribution.html.erb
COPY app/views/submit_form/_docuseal_logo.html.erb /app/app/views/submit_form/_docuseal_logo.html.erb
COPY app/views/start_form/_docuseal_logo.html.erb /app/app/views/start_form/_docuseal_logo.html.erb
COPY config/initializers/zz_lizont_page.rb /app/config/initializers/zz_lizont_page.rb
COPY app/views/submit_form/show.html.erb /app/app/views/submit_form/show.html.erb
COPY app/views/submit_form/_submission_form.html.erb /app/app/views/submit_form/_submission_form.html.erb
COPY app/views/submit_form/completed.html.erb /app/app/views/submit_form/completed.html.erb
COPY app/views/submit_form/expired.html.erb /app/app/views/submit_form/expired.html.erb
COPY app/views/submit_form/declined.html.erb /app/app/views/submit_form/declined.html.erb
COPY app/views/submit_form/awaiting.html.erb /app/app/views/submit_form/awaiting.html.erb
COPY app/views/submit_form/archived.html.erb /app/app/views/submit_form/archived.html.erb
COPY app/views/submit_form/delegated.html.erb /app/app/views/submit_form/delegated.html.erb
COPY app/views/submit_form/_decline_form.html.erb /app/app/views/submit_form/_decline_form.html.erb
COPY app/views/submit_form/email_2fa.html.erb /app/app/views/submit_form/email_2fa.html.erb
COPY app/views/lizont/ /app/app/views/lizont/
# #1007 : le parcours du signataire (arrivée, colonne des étapes, barre du bas) : public/lizont/parcours.js lit
# l'état du formulaire de DocuSeal sans jamais l'écrire.
COPY public/lizont/ /app/public/lizont/
# #1010 : les paquets du formulaire recompilés (manifeste compris), à la place de ceux de l'image.
RUN rm -rf /app/public/packs
COPY --chown=docuseal:docuseal --from=packs /app/public/packs /app/public/packs
# #1017 : la racine (/) pour qui n'est pas connecté : une page Lizont, sans lien vers la connexion d'administration.
COPY app/views/pages/landing.html.erb /app/app/views/pages/landing.html.erb
COPY config/initializers/zz_lizont_landing.rb /app/config/initializers/zz_lizont_landing.rb
