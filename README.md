# Lizont · page de signature

Les retouches que Lizont apporte à [DocuSeal](https://github.com/docusealco/docuseal) 3.4.1 (logiciel de signature électronique open source, licence AGPL-3.0) pour la page de signature de signature.lizont.com.

Ce dépôt contient uniquement ces retouches : vues, feuille de style, script du parcours du signataire, initialiseurs et Dockerfile. Il est publié pour respecter la licence AGPL-3.0 de DocuSeal, qui demande d'offrir aux utilisateurs d'une version modifiée le code de ces modifications.

- `Dockerfile` : l'image officielle de DocuSeal 3.4.1, plus ces fichiers. Une première étape recompile le formulaire de signature (composants Vue de DocuSeal) depuis l'archive officielle 3.4.1, dont l'empreinte sha256 est vérifiée, avec nos versions des composants de `src/` ; seuls les paquets compilés remplacent ceux de l'image, le moteur de DocuSeal n'est pas modifié.
- `src/` : nos versions des composants du formulaire (`app/javascript/submission_form/` : form, signature_step, area, text_step, date_step) et la configuration Tailwind du formulaire.
- `app/views/` : la page de signature (arrivée, document, signature, refus, fins) et la page d'accueil de la racine.
- `public/lizont/` : la feuille de style, le script du parcours et la fleur de Lizont.
- `config/initializers/` et `app/controllers/` : la porte d'API qui crée un modèle à partir d'un PDF, et la configuration au démarrage.

Propulsé par DocuSeal. Licence : AGPL-3.0 (voir `LICENSE`).
