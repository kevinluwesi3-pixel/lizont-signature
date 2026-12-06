# frozen_string_literal: true

# Lizont (#1017) : la racine de signature.lizont.com, pour qui n'est pas connecté, montre la page Lizont
# (app/views/pages/landing.html.erb) SANS le gabarit de l'application : la barre de DocuSeal porte un lien vers la
# connexion d'administration, qui ne doit pas se trouver depuis la racine. Seul ce rendu change : un administrateur
# connecté arrive comme avant sur son tableau de bord, et /sign_in reste à son adresse.
Rails.application.config.to_prepare do
  DashboardController.class_eval do
    private

    def maybe_render_landing
      return if signed_in?

      render 'pages/landing', layout: false
    end
  end
end
