# DocuSeal de Lizont (#993) : l'image officielle, version figée, plus deux fichiers à nous.
#   - Api::LizontTemplatesController : POST /api/lizont/templates crée un modèle depuis un PDF (en base64) avec le jeton
#     d'API, ce que l'édition libre ne permet que par l'interface ;
#   - zz_lizont.rb : la route, puis au démarrage le jeton d'API de l'administrateur et le webhook vers Lizont, tirés des
#     variables LIZONT_API_TOKEN et LIZONT_WEBHOOK_URL (rien n'est écrit si elles manquent).
# Railway construit ce dossier (racine du service : infra/docuseal). Monter de version = changer la balise ci-dessous,
# jamais « latest » (une base migrée ne redescend pas).
FROM docuseal/docuseal:3.4.1

# DATABASE_URL vient de Railway à l'exécution (variable du service, liée à Postgres) : rien de figé dans l'image.

COPY app/controllers/api/lizont_templates_controller.rb /app/app/controllers/api/lizont_templates_controller.rb
COPY config/initializers/zz_lizont.rb /app/config/initializers/zz_lizont.rb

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
COPY app/views/lizont/ /app/app/views/lizont/
# #1007 : le parcours du signataire (arrivée, colonne des étapes, barre du bas) : public/lizont/parcours.js lit
# l'état du formulaire de DocuSeal sans jamais l'écrire.
COPY public/lizont/ /app/public/lizont/
