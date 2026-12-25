# frozen_string_literal: true

# Lizont (#1316) : la version des fichiers de public/lizont (styles, scripts) tirée de leur CONTENU.
# Ces fichiers sont servis avec un cache de 180 jours (public_file_server) : sans nouvelle adresse, un navigateur qui les a
# déjà garde l'ancienne version. Le numéro écrit à la main (?v=16) avait été oublié le 25/12 (trois changements de
# styles sans hausse). Ici l'adresse change dès que le fichier change, et jamais sinon.
require 'digest'

module LizontAssets
  ROOT = Rails.root.join('public', 'lizont')
  @versions = {}

  module_function

  # Adresse publique d'un fichier de public/lizont avec sa version (12 caractères de son empreinte).
  def path(name)
    "/lizont/#{name}?v=#{version(name)}"
  end

  def version(name)
    @versions[name] ||= begin
      file = ROOT.join(name)
      file.file? ? Digest::SHA256.file(file).hexdigest[0, 12] : 'absent'
    end
  end
end
