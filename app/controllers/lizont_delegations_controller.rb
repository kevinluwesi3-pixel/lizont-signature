# frozen_string_literal: true

# Lizont (#1222) : « Ce n'est pas moi qui signe » sur la page du signataire. Le signataire donne le nom et l'adresse de
# la personne qui signera à sa place ; RIEN ne part vers elle : la demande est gardée sur le signataire (métadonnées,
# avec l'heure, l'adresse IP et le navigateur de celui qui la fait), puis Lizont en est prévenu (le webhook « form.viewed »
# le fait relire) et Kevin accepte ou refuse dans l'app. Mêmes gardes que la délégation de DocuSeal : un lien encore
# ouvert (ni signé, ni refusé, ni archivé, ni expiré), pas un simple lecteur, et la délégation permise par Lizont pour
# cette demande (metadata.lizont_delegation). Une demande par signataire tant que Kevin n'a pas tranché.
class LizontDelegationsController < ApplicationController
  skip_before_action :authenticate_user!
  skip_authorization_check

  def create
    submitter = Submitter.find_by!(slug: params[:slug])
    metadata = submitter.metadata.to_h
    open = !submitter.declined_at? && !submitter.completed_at? && !submitter.submission.archived_at? &&
           !submitter.submission.expired? && !submitter.viewer? && metadata['lizont_delegation'] == 'on' &&
           metadata['lizont_delegation_request'].blank? && metadata['lizont_delegated_from'].blank? &&
           Submitters::AuthorizedForForm.call(submitter, current_user, request)
    return redirect_to submit_form_path(submitter.slug) unless open

    email = Submissions.normalize_email(params[:email])
    name = params[:name].to_s.squish.first(80)
    own = [submitter.email, *submitter.submission.submitters.map(&:email)].compact.map(&:downcase)
    if name.blank? || LizontDelegation.bad_name?(name) || email.blank? || !email.match?(User::VALIDATE_EMAIL_REGEXP) ||
       email.length > 254 || own.include?(email.downcase)
      return redirect_to submit_form_path(submitter.slug, lizont_delegation: 'invalid')
    end

    submitter.update!(metadata: metadata.except('lizont_delegation_refused_at', 'lizont_delegation_refused_reason').merge(
      'lizont_delegation_request' => { 'name' => name, 'email' => email, 'at' => Time.current.iso8601,
                                       'ip' => request.remote_ip.to_s.first(64),
                                       'ua' => request.user_agent.to_s.first(400),
                                       # Ce que l'acceptation videra (noms des champs), pour la carte de Kevin.
                                       'cleared' => LizontDelegation.cleared_labels(submitter) }
    ))
    WebhookUrls.enqueue_events(submitter, 'form.viewed')
    redirect_to submit_form_path(submitter.slug)
  end
end
