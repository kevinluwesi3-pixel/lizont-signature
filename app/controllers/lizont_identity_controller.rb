# frozen_string_literal: true

# Lizont (#1218) : « Vérifions que c'est vous », la page d'un signataire « Renforcé » (vue submit_form/email_2fa).
#   POST /lizont/s/:slug/code        envoyer (ou renvoyer, après 30 s) le code à six chiffres, PAR Lizont ;
#   POST /lizont/s/:slug/code/check  le juger, PAR Lizont ; juste = la session ouverte (le temps de la signature), et
#                                    l'événement « email_verified » au journal d'audit de DocuSeal (IP, navigateur).
# Rien n'est jugé ici : plafonds, essais, durée et preuve vivent chez Lizont (lib/signature/levels.ts). La page ne
# reçoit qu'un mot d'état et un nombre (`lz`, `n`) : jamais le code ni l'adresse dans une adresse web.
class LizontIdentityController < ApplicationController
  skip_before_action :authenticate_user!
  skip_authorization_check

  before_action :load_submitter

  def create
    return redirect_to submit_form_path(@submitter.slug) unless open?

    RateLimit.call("lizont-code-send-#{@submitter.id}", limit: 4, ttl: 1.minute, enabled: true)
    out = LizontIdentity.call('start', @submitter, request.remote_ip)
    return open_without_code if LizontIdentity.not_required?(out)

    state, n = LizontIdentity.page_state('start', out)
    redirect_to submit_form_path(@submitter.slug, **{ lz: state, n: }.compact)
  rescue RateLimit::LimitApproached
    redirect_to submit_form_path(@submitter.slug, lz: 'limit')
  end

  def update
    return redirect_to submit_form_path(@submitter.slug) unless open?

    RateLimit.call("lizont-code-check-#{@submitter.id}", limit: 10, ttl: 1.minute, enabled: true)
    code = params[:code].to_s.gsub(/\D/, '')[0, 6]
    out = LizontIdentity.call('check', @submitter, request.remote_ip, code)
    return open_without_code if LizontIdentity.not_required?(out)

    state, n = LizontIdentity.page_state('check', out)
    if out[:status] == 200
      LizontIdentity.open_session(cookies, @submitter, Rails.env.production?)
      SubmissionEvents.create_with_tracking_data(@submitter, 'email_verified', request,
                                                 { email: @submitter.email, method: 'lizont_code' })
      return redirect_to submit_form_path(@submitter.slug)
    end

    redirect_to submit_form_path(@submitter.slug, **{ lz: state, n: }.compact)
  rescue RateLimit::LimitApproached
    redirect_to submit_form_path(@submitter.slug, lz: 'limit')
  end

  private

  # Lizont ne demande plus rien à ce signataire (son niveau a changé) : la session s'ouvre, sans « e-mail vérifié ».
  def open_without_code
    LizontIdentity.open_session(cookies, @submitter, Rails.env.production?)
    redirect_to submit_form_path(@submitter.slug)
  end

  def load_submitter
    @submitter = Submitter.find_by!(slug: params[:slug])
  end

  # Un lien encore ouvert, qui demande une vérification (signé ou retiré : la page de fin ou « plus rien à signer »).
  def open?
    LizontIdentity.required?(@submitter) && !LizontIdentity.finished?(@submitter) &&
      !LizontIdentity.withdrawn?(@submitter) && !@submitter.declined_at? &&
      !@submitter.submission.archived_at? && !@submitter.submission.expired?
  end
end
