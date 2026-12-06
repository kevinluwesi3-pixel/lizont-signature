# Lizont · page de signature

Les retouches que Lizont apporte à [DocuSeal](https://github.com/docusealco/docuseal) 3.4.1 (logiciel de signature électronique open source, licence AGPL-3.0) pour la page de signature de signature.lizont.com.

Ce dépôt contient uniquement ces retouches : vues, feuille de style, script du parcours du signataire, initialiseurs et Dockerfile. Il est publié pour respecter la licence AGPL-3.0 de DocuSeal, qui demande d'offrir aux utilisateurs d'une version modifiée le code de ces modifications.

- `Dockerfile` : l'image officielle de DocuSeal 3.4.1, plus ces fichiers.
- `app/views/` : la page de signature (arrivée, document, signature, fins).
- `public/lizont/` : la feuille de style, le script du parcours et la fleur de Lizont.
- `config/initializers/` et `app/controllers/` : la porte d'API qui crée un modèle à partir d'un PDF, et la configuration au démarrage.

Propulsé par DocuSeal. Licence : AGPL-3.0 (voir `LICENSE`).
