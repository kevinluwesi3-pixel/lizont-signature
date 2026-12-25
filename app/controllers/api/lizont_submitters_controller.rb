# frozen_string_literal: true

# Lizont (#1222, #1229) : deux portes de l'API, au jeton d'API (Lizont seul), sur UN signataire d'un envoi.
#   POST /api/lizont/submitters/:id/delegation { decision: accept | refuse, name, email }
#     La délégation demandée par le signataire sur sa page (« Ce n'est pas moi qui signe »), tranchée par Kevin dans
#     Lizont. « accept » fait ce que fait la délégation de DocuSeal (SubmitFormDelegateController) : l'ancienne identité
#     gardée (submitter_versions), l'événement « delegate_form » au journal d'audit, un lien NEUF (l'ancien ne marche
#     plus) ; mais AUCUN e-mail : c'est Lizont qui invite le remplaçant. « refuse » le dit à la page.
#   POST /api/lizont/submitters/:id/withdraw
#     Un membre d'un groupe « un seul suffit » dont un autre membre a signé : il devient simple lecteur de l'envoi
#     (is_viewer, comme DocuSeal le fait d'un rôle sans champ), son lien est coupé, puis l'envoi se finit s'il ne manquait
#     que lui (le même travail que la dernière signature : PDF signé, journal, webhook « submission.completed »).
# Un signataire qui a déjà signé ou refusé, un envoi archivé ou expiré : 422, rien ne change.
#   GET /api/lizont/capabilities : ce que cette image sait faire ({ parcours: 1 }) ; Lizont ne propose un groupe « un
#     seul suffit » ni n'accepte une délégation tant que l'image ne l'annonce pas (une image d'avant répond 404).
module Api
  class LizontSubmittersController < ApiBaseController
    before_action :load_submitter, except: :capabilities

    def capabilities
      authorize!(:read, current_user)
      # #1224 : formules = les champs calculés sont posés dans le PDF signé (config/initializers/zz_lizont_formulas.rb).
      # #1218 : niveaux = la page demande le code d'un signataire « Renforcé » (zz_lizont_identity.rb) avant le document.
      # Seulement si la page peut joindre Lizont (adresse et secret posés) : sinon Lizont refuse un envoi « Renforcé ».
      render json: { parcours: 1, formules: 1, niveaux: LizontIdentity.ready? ? 1 : 0 }
    end

    def delegation
      return closed if closed?

      metadata = @submitter.metadata.to_h
      case params[:decision].to_s
      when 'refuse'
        # « invalid » : refusée par la règle de Lizont (déjà dans la demande, en copie, l'adresse de l'expéditeur), pas
        # par Kevin ; la page dit laquelle des deux.
        @submitter.update!(metadata: metadata.except('lizont_delegation_request')
                                             .merge('lizont_delegation_refused_at' => Time.current.iso8601,
                                                    'lizont_delegation_refused_reason' => params[:reason].to_s == 'invalid' ? 'invalid' : 'sender'))
        render json: { id: @submitter.id, slug: @submitter.slug }
      when 'accept'
        email = Submissions.normalize_email(params[:email])
        name = params[:name].to_s.squish.first(80)
        if email.blank? || !email.match?(User::VALIDATE_EMAIL_REGEXP) || name.blank? || LizontDelegation.bad_name?(name) ||
           metadata['lizont_delegated_from'].present?
          return render json: { error: 'Invalid delegate' }, status: :unprocessable_content
        end

        asked = metadata['lizont_delegation_request'].is_a?(Hash) ? metadata['lizont_delegation_request'] : {}
        old_slug = @submitter.slug
        ApplicationRecord.transaction do
          @submitter.submitter_versions.create!(slug: old_slug, email: @submitter.email, name: @submitter.name,
                                                phone: @submitter.phone)
          SubmissionEvents.create_with_tracking_data(@submitter, 'delegate_form', request,
                                                     { old_email: @submitter.email, email:,
                                                       lizont_asked_at: asked['at'], lizont_asked_ip: asked['ip'],
                                                       lizont_accepted_by: 'sender' }.compact)
          # Rien de ce qui vient du délégant ne reste (vérificateur du 23/12) : ni ses valeurs tapées ou posées, ni son
          # nom et son adresse dans les champs « remplir depuis » ; ceux-ci reçoivent ceux du remplaçant, ceux de sa fiche
          # (téléphone, société, adresse) sont vidés : le remplaçant les écrit.
          fills = LizontDelegation.fill_values(@submitter, name:, email:)
          # Les champs vidés (téléphone, société, adresse du délégant) deviennent modifiables : verrouillés et vides, ils
          # sortiraient vides du PDF signé.
          LizontDelegation.unlock_cleared(@submitter, fills)
          @submitter.update!(email:, name:, phone: nil, slug: SecureRandom.base58(14), opened_at: nil, values: fills,
                             preferences: @submitter.preferences.to_h.merge('default_values' => fills.compact_blank),
                             metadata: metadata.except('lizont_delegation_request', 'lizont_delegation_refused_at',
                                                       'lizont_delegation_refused_reason')
                                               .merge('lizont_delegated_from' => @submitter.name.to_s.first(80)))
        end
        render json: { id: @submitter.id, slug: @submitter.slug, email: @submitter.email, name: @submitter.name }
      else
        render json: { error: 'Invalid decision' }, status: :unprocessable_content
      end
    end

    def withdraw
      # Un membre qui a REFUSÉ avant que l'autre signe se retire aussi (sinon l'envoi ne finit jamais) ; jamais celui qui
      # a signé, ni un envoi archivé ou expiré.
      if @submitter.completed_at? || @submitter.submission.archived_at? || @submitter.submission.expired?
        return closed
      end

      submission = @submitter.submission
      list = Array(submission.template_submitters.presence || submission.template&.submitters).map(&:dup)
      entry = list.find { |s| s['uuid'] == @submitter.uuid }
      return render json: { error: 'Unknown role' }, status: :unprocessable_content unless entry

      completed = false
      ApplicationRecord.transaction do
        entry['is_viewer'] = true
        submission.update!(template_submitters: list)
        @submitter.update!(slug: SecureRandom.base58(14),
                           metadata: @submitter.metadata.to_h.merge('lizont_withdrawn_at' => Time.current.iso8601))
      end
      completed = Submissions.maybe_update_completed_at(submission.reload)
      if completed
        last = submission.submitters.where.not(completed_at: nil).order(:completed_at).last
        ProcessSubmitterCompletionJob.perform_async('submitter_id' => last.id, 'is_last' => true) if last
      end
      render json: { ok: true, completed: }
    end

    private

    def load_submitter
      @submitter = Submitter.find(params[:id])
      authorize!(:update, @submitter)
    end

    def closed?
      @submitter.completed_at? || @submitter.declined_at? || @submitter.submission.archived_at? ||
        @submitter.submission.expired?
    end

    def closed
      render json: { error: 'Submitter is closed' }, status: :unprocessable_content
    end
  end
end
