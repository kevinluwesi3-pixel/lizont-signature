# frozen_string_literal: true

require 'base64'
require 'json'
require 'net/http'
require 'openssl'
require 'uri'

# Lizont (#1218) : le niveau « Renforcé » d'un signataire, comme Yousign. Lizont pose `lizont_level` dans les métadonnées
# du signataire (« email_code ») ; au premier accès, la page demande un code à six chiffres reçu par e-mail AVANT de
# montrer le document. Le code ne vit PAS ici : il est envoyé et jugé par Lizont (POST /api/signature/identity, serveur à
# serveur, le secret du webhook en X-Lizont-Token), qui garde les plafonds, les essais et la preuve. Ici :
#  1. la porte : DocuSeal sait déjà fermer CHAQUE route du formulaire (voir, remplir, téléverser, refuser, télécharger,
#     déléguer) tant que `Submitters::AuthorizedForForm.pass_email_2fa?` est faux, et rendre alors la vue `email_2fa` ;
#     pour un signataire qui vérifie, cette question ne répond oui qu'avec la session ouverte par Lizont (cookie chiffré,
#     lié au lien ET à l'adresse du signataire, 12 h au plus, le temps de la signature) ; un lien transféré ne suffit plus ;
#  2. le laissez-passer de la signature en personne (#1228) : `?lizont_pass=` signé par Lizont pour CE lien, dix minutes,
#     ouvre la session sur l'iPad tendu par Kevin (il est là), puis disparaît de l'adresse ;
#  3. le code natif de DocuSeal (submit_form_email_2fa) est fermé : jamais un e-mail de DocuSeal.
# Ce module se charge sans Rails (test/identite_test.rb) : la règle du laissez-passer est celle de lib/signature/levels.ts.
module LizontIdentity
  PASS_TTL = 600
  SESSION_TTL = 12 * 3600
  COOKIE = :lizont_identity

  module_function

  def secret
    ENV['LIZONT_WEBHOOK_SECRET'].to_s
  end

  def level(submitter)
    submitter.respond_to?(:metadata) ? submitter.metadata.to_h['lizont_level'].to_s : ''
  end

  # Un niveau inconnu (un Lizont plus récent : SMS, identité) compte aussi : mieux vaut demander que tout ouvrir.
  def required?(submitter)
    l = level(submitter)
    !l.empty? && l != 'simple'
  end

  def b64(bytes)
    Base64.urlsafe_encode64(bytes, padding: false)
  end

  def pass_key(shared)
    b64(OpenSSL::HMAC.digest('SHA256', shared, 'lizont-identity-pass-v1'))
  end

  def pass_signature(key, slug, exp)
    b64(OpenSSL::HMAC.digest('SHA256', key, "lizont-pass|#{slug}|#{exp}"))[0, 43]
  end

  def same?(a, b)
    a.bytesize == b.bytesize && OpenSSL.fixed_length_secure_compare(a, b)
  end

  # « v1.<fin en secondes>.<signature> », pour CE lien, pas expiré, jamais plus de dix minutes (une minute de marge).
  def pass_valid?(shared, slug, pass, now = Time.now.to_i)
    m = /\Av1\.(\d{10})\.([A-Za-z0-9_-]{43})\z/.match(pass.to_s)
    return false unless m && shared.to_s.length >= 6

    exp = m[1].to_i
    return false if exp < now || exp > now + PASS_TTL + 60

    same?(pass_signature(pass_key(shared), slug, exp), m[2])
  end

  # L'empreinte de l'adresse du signataire dans le cookie : une délégation acceptée (autre adresse) ferme la session.
  def mail_mark(email)
    b64(OpenSSL::Digest::SHA256.digest(email.to_s.downcase.strip))[0, 22]
  end

  def session_value(submitter, now = Time.now.to_i)
    { 'slug' => submitter.slug, 'mail' => mail_mark(submitter.email), 'at' => now }
  end

  def session_valid?(value, submitter, now = Time.now.to_i)
    v = value.is_a?(String) ? (JSON.parse(value) rescue nil) : value
    return false unless v.is_a?(Hash)

    at = v['at'].to_i
    v['slug'] == submitter.slug && v['mail'] == mail_mark(submitter.email) && at <= now + 60 && now - at < SESSION_TTL
  end

  def verified?(submitter, cookie_jar)
    session_valid?(cookie_jar.encrypted[COOKIE], submitter)
  rescue StandardError
    false
  end

  # La session : un cookie chiffré de navigateur (sans date : il part à la fermeture), borné à 12 h par sa valeur.
  # Sécurisé (https seulement) en production, sauf FORCE_SSL=false (le banc local, en http).
  def open_session(cookies, submitter, production)
    secure = production && ENV['FORCE_SSL'].to_s != 'false'
    cookies.encrypted[COOKIE] = { value: session_value(submitter), httponly: true, secure:, same_site: :lax }
  end

  # L'adresse de Lizont : LIZONT_IDENTITY_URL si posée (le banc local), sinon celle du webhook où « webhook » devient
  # « identity ». https seulement hors banc (le secret voyage dans l'en-tête).
  # En production, l'adresse posée à la main est https, sauf le banc local (LIZONT_BANC=1, hôte de la machine) : le
  # secret voyage dans l'en-tête, jamais en clair sur un réseau.
  BANC_HOSTS = %w[host.lima.internal host.docker.internal localhost 127.0.0.1].freeze

  def production?
    defined?(Rails) ? Rails.env.production? : ENV['RAILS_ENV'] == 'production'
  end

  def endpoint
    explicit = ENV['LIZONT_IDENTITY_URL'].to_s
    if explicit.match?(%r{\Ahttps://[^\s]+\z})
      return explicit
    elsif explicit.match?(%r{\Ahttp://[^\s]+\z})
      host = (URI(explicit).host rescue nil)
      banc = ENV['LIZONT_BANC'] == '1' && BANC_HOSTS.include?(host)
      return (!production? || banc) ? explicit : nil
    end

    hook = ENV['LIZONT_WEBHOOK_URL'].to_s
    return nil unless hook.match?(%r{\Ahttps://[^\s]+/api/signature/webhook\z})

    hook.sub(%r{/api/signature/webhook\z}, '/api/signature/identity')
  end

  # La page sait demander le code : l'adresse de Lizont ET le secret partagé (32 caractères au moins). Sinon l'image ne
  # l'annonce pas (capabilities), et Lizont refuse d'envoyer un signataire « Renforcé » vers elle.
  def ready?
    !endpoint.nil? && secret.length >= 32
  end

  # Plus rien à signer : signé, ou retiré de son groupe (lecteur). La porte ne s'applique plus : un signé va à la page de
  # fin comme un signataire simple (DocuSeal y garde sa règle du téléchargement), un retiré voit « plus rien à signer »,
  # jamais le document. Refusé, expiré, archivé : DocuSeal rend déjà sa page avant la porte.
  def finished?(submitter)
    !submitter.completed_at.nil? || !submitter.submission&.completed_at.nil?
  rescue StandardError
    false
  end

  def withdrawn?(submitter)
    submitter.respond_to?(:viewer?) && submitter.viewer?
  rescue StandardError
    false
  end

  # LA règle de la page sans session (pure, jouée par le test Ruby) : nil = la porte habituelle (le code), sinon la page
  # d'état à rendre. Jamais le document ni le PDF signé pour un signataire qui vérifie sans sa session.
  def locked_page(required:, verified:, withdrawn:, finished:)
    return nil if !required || verified
    return 'lizont/withdrawn' if withdrawn

    finished ? 'lizont/signed_locked' : nil
  end

  # Lizont dit que ce signataire n'a rien à prouver (son niveau a changé) : la page s'ouvre.
  def not_required?(out)
    out[:status] == 409 && out[:body]['error'] == 'not_required'
  end

  # Un appel à Lizont : { status:, body: } ; jamais une exception (503 si Lizont ne répond pas).
  def call(step, submitter, ip, code = nil)
    url = endpoint
    return { status: 503, body: {} } if url.nil? || secret.length < 32

    uri = URI(url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = 5
    http.read_timeout = 15
    req = Net::HTTP::Post.new(uri.request_uri, 'content-type' => 'application/json', 'x-lizont-token' => secret)
    req.body = { step:, submission_id: submitter.submission_id, submitter_id: submitter.id, slug: submitter.slug,
                 ip: ip.to_s[0, 64], code: }.compact.to_json
    res = http.request(req)
    body = begin
      JSON.parse(res.body.to_s)
    rescue StandardError
      {}
    end
    { status: res.code.to_i, body: body.is_a?(Hash) ? body : {} }
  rescue StandardError
    { status: 503, body: {} }
  end

  # La réponse de Lizont en un mot pour la page (`lz` de l'adresse, jamais une donnée personnelle) et un nombre.
  def page_state(step, out)
    b = out[:body]
    case [out[:status], b['error']]
    in [200, _] then step == 'start' ? ['sent', nil] : ['ok', nil]
    in [429, 'too_soon'] then ['wait', b['retry_in'].to_i.clamp(1, 60)]
    in [429, 'too_many_tries'] then ['tries', nil]
    in [429, _] then ['limit', nil]
    in [422, 'wrong_code'] then ['wrong', b['remaining'].to_i.clamp(0, 5)]
    in [410, _] | [404, 'no_code'] then ['expired', nil]
    in [409, 'not_required'] then ['ok', nil]
    in [404, _] | [409, _] then ['closed', nil]
    else ['error', nil]
    end
  end
end

# La porte : pour un signataire qui vérifie, seule la session de Lizont ouvre le formulaire (le cookie natif de DocuSeal,
# `email_2fa_slug`, ne compte pas : son code natif est fermé).
module LizontIdentityGate
  # Pour un signataire qui vérifie, TOUTES les routes du formulaire (valeurs, téléversement, refus, téléchargements, page
  # de fin) exigent la session de Lizont, signé ou non : un lien transféré après la signature ne montre ni le document ni
  # le PDF signé. La page elle-même ne coince personne (LizontIdentityPass) : sans session, un signé lit « C'est signé »,
  # un retiré « plus rien à signer ».
  def pass_email_2fa?(submitter, request)
    return super unless submitter && LizontIdentity.required?(submitter)

    LizontIdentity.verified?(submitter, request.cookie_jar)
  end
end

# La page du signataire qui vérifie, sans session : jamais le document, jamais le code pour qui n'a plus rien à faire.
module LizontIdentityPass
  private

  # La page de l'état, sans session : retiré = « plus rien à signer » ; signé (ou tout l'envoi fini) = « C'est signé »,
  # sans vignette ni bouton (l'exemplaire arrive par e-mail). nil = la porte habituelle.
  def lizont_locked_page(submitter)
    return nil unless submitter

    LizontIdentity.locked_page(required: LizontIdentity.required?(submitter),
                               verified: LizontIdentity.verified?(submitter, request.cookie_jar),
                               withdrawn: LizontIdentity.withdrawn?(submitter), finished: LizontIdentity.finished?(submitter))
  end

  def lizont_identity_pass
    pass = params[:lizont_pass].to_s
    submitter = Submitter.find_by(slug: params[:slug])
    unless pass.empty?
      if submitter && LizontIdentity.required?(submitter) && LizontIdentity.secret.length >= 32 &&
         LizontIdentity.pass_valid?(LizontIdentity.secret, submitter.slug, pass)
        LizontIdentity.open_session(cookies, submitter, Rails.env.production?)
      end
      # Le laissez-passer ne reste jamais dans l'adresse (historique, partage d'écran), valable ou non.
      return redirect_to submit_form_path(params[:slug], **request.query_parameters.except('lizont_pass').symbolize_keys)
    end
    page = lizont_locked_page(submitter)
    return unless page

    @submitter = submitter
    render page, layout: 'form'
  end

  # La page de fin (/s/:slug/completed) d'un signataire qui vérifie, sans session : la même page d'état, jamais la vraie
  # (sa vignette et son bouton Télécharger).
  def lizont_identity_completed
    submitter = Submitter.find_by(slug: params[:submit_form_slug] || params[:slug])
    return unless submitter && LizontIdentity.required?(submitter) && !LizontIdentity.verified?(submitter, request.cookie_jar)

    @submitter = submitter
    render(lizont_locked_page(submitter) || 'lizont/signed_locked', layout: 'form')
  end
end

# Le PDF signé (/s/:slug/documents, /submitters/:slug/download) : pour un signataire qui vérifie, la session de Lizont
# d'abord, même avec la signature d'adresse de DocuSeal (40 min) ; un administrateur connecté passe.
module LizontIdentityDownload
  private

  def lizont_identity_download
    slug = params[:submit_form_slug] || params[:submitter_slug]
    submitter = Submitter.find_by(slug: slug)
    return unless submitter && LizontIdentity.required?(submitter)
    return if current_user || LizontIdentity.verified?(submitter, request.cookie_jar)

    head :not_found
  end
end

# Les images des pages (/preview/:signed_key) : la clé sort seulement des pages ouvertes (formulaire, fin vérifiée). Pour
# un envoi dont TOUS les signataires vérifient (un signataire simple voit déjà le document par son seul lien), la session
# de l'un d'eux est exigée ; le compte de l'administrateur passe.
module LizontIdentityPreview
  private

  def lizont_identity_preview
    data = ApplicationRecord.signed_id_verifier.verified(params[:signed_key], purpose: :attachment)
    attachment = if data.is_a?(Array) && data.compact.size == 2
                   ActiveStorage::Attachment.find_by(id: data[0], uuid: data[1])
                 elsif data
                   ActiveStorage::Attachment.find_by(uuid: data)
                 end
    return unless attachment

    record = attachment.record
    submitters = case record
                 when Template then Submitter.joins(:submission).where(submissions: { template_id: record.id }).to_a
                 when Submission then record.submitters.to_a
                 else []
                 end
    people = submitters.reject { |s| s.respond_to?(:viewer?) && s.viewer? && !LizontIdentity.required?(s) }
    return if people.empty? || !people.all? { |s| LizontIdentity.required?(s) }
    return if request.env['warden']&.user(:user)
    return if people.any? { |s| LizontIdentity.verified?(s, request.cookie_jar) }

    head :not_found
  rescue StandardError
    head :not_found
  end
end

if defined?(Rails)
  Rails.application.config.to_prepare do
    if defined?(Submitters::AuthorizedForForm)
      sc = Submitters::AuthorizedForForm.singleton_class
      sc.prepend(LizontIdentityGate) unless sc.ancestors.include?(LizontIdentityGate)
    end
    if defined?(SubmitFormController) && !SubmitFormController.ancestors.include?(LizontIdentityPass)
      SubmitFormController.include(LizontIdentityPass)
      SubmitFormController.prepend_before_action :lizont_identity_pass, only: :show
      SubmitFormController.prepend_before_action :lizont_identity_completed, only: :completed
    end
    if defined?(SubmitFormCompletedDownloadController) && !SubmitFormCompletedDownloadController.ancestors.include?(LizontIdentityDownload)
      SubmitFormCompletedDownloadController.include(LizontIdentityDownload)
      SubmitFormCompletedDownloadController.prepend_before_action :lizont_identity_download
    end
    if defined?(PreviewDocumentPageController) && !PreviewDocumentPageController.ancestors.include?(LizontIdentityPreview)
      PreviewDocumentPageController.include(LizontIdentityPreview)
      PreviewDocumentPageController.prepend_before_action :lizont_identity_preview
    end
  end

  # Le code tapé et le laissez-passer ne vont jamais en clair dans les journaux de DocuSeal.
  Rails.application.config.filter_parameters += [/\Acode\z/, /\Alizont_pass\z/]

  Rails.application.routes.prepend do
    # Le code natif de DocuSeal (son e-mail, son cookie) : fermé, Lizont envoie le sien.
    put 'submit_form_email_2fa', to: ->(_env) { [404, { 'content-type' => 'text/plain' }, ['Not found']] }
    post 'submit_form_email_2fa', to: ->(_env) { [404, { 'content-type' => 'text/plain' }, ['Not found']] }
    post 'lizont/s/:slug/code', to: 'lizont_identity#create', as: :lizont_identity_code
    post 'lizont/s/:slug/code/check', to: 'lizont_identity#update', as: :lizont_identity_check
  end
end
