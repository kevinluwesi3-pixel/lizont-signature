# frozen_string_literal: true

# Lizont (#1005) : ce que les pages du signataire disent en tête (qui invite, combien de pages, l'échéance), en français
# et sans dépendre de la langue du navigateur. Lu seulement par nos vues (app/views/lizont, submit_form) : aucun
# comportement de DocuSeal ne change. Une donnée absente = la ligne se tait, jamais une erreur.
module LizontPage
  MONTHS = %w[janvier février mars avril mai juin juillet août septembre octobre novembre décembre].freeze
  DAYS = %w[dimanche lundi mardi mercredi jeudi vendredi samedi].freeze

  module_function

  def document_name(submission)
    submission.name.presence || submission.template&.name.presence || 'Document'
  end

  # L'expéditeur : celui qui a créé l'envoi, sinon l'auteur du modèle. Rien de sûr = nil (la page dit « Vous êtes
  # invité à signer »).
  def sender_name(submission, submitter = nil)
    # Le nom posé par Lizont à l'envoi (metadata.lizont_sender) d'abord : le compte DocuSeal n'est que l'administrateur.
    from_lizont = submitter.respond_to?(:metadata) ? submitter.metadata.to_h['lizont_sender'].to_s.squish : ''
    return from_lizont if from_lizont.present?

    user = submission.created_by_user || submission.template&.author
    name = user.respond_to?(:full_name) ? user.full_name.to_s.squish : ''
    name.presence
  rescue StandardError
    nil
  end

  def page_count(submission)
    submission.schema_documents.sum do |doc|
      doc.metadata.dig('pdf', 'number_of_pages').to_i.nonzero? || doc.preview_images.size
    end
  rescue StandardError
    0
  end

  def pages_label(count)
    return nil unless count.to_i.positive?

    count == 1 ? '1 page' : "#{count} pages"
  end

  # « lundi 4 janvier 2027 », à l'heure du compte (Paris pour Lizont).
  def fr_date(time, zone = nil)
    return nil unless time

    t = zone.present? ? time.in_time_zone(zone) : time
    "#{DAYS[t.wday]} #{t.day} #{MONTHS[t.month - 1]} #{t.year}"
  end

  def meta_line(submission, zone)
    parts = ['PDF', pages_label(page_count(submission))]
    parts << "à signer avant le #{fr_date(submission.expire_at, zone)}" if submission.expire_at
    parts.compact.join(' · ')
  end

  SIGN_TYPES = %w[signature initials].freeze
  SKIP_TYPES = %w[heading strikethrough].freeze

  # Le prénom du signataire, pour « Camille, votre signature a bien été prise en compte ». Rien = nil.
  def first_name(submitter)
    submitter&.name.to_s.squish.split(' ').first.presence
  end

  # « il y a 2 minutes » : quand l'invitation est partie (sent_at), sinon quand l'envoi a été créé.
  def time_ago(time, now = Time.current)
    return nil unless time

    s = (now - time).to_i
    return "à l'instant" if s < 60

    m = s / 60
    return "il y a #{m} minute#{'s' if m > 1}" if m < 60

    h = m / 60
    return "il y a #{h} heure#{'s' if h > 1}" if h < 24

    d = h / 24
    d == 1 ? 'hier' : "il y a #{d} jours"
  end

  def documents_label(count)
    count.to_i == 1 ? '1 document' : "#{count.to_i} documents"
  end

  # Les champs que CE signataire remplit (pas ceux des autres, pas les lectures seules ni les titres).
  def own_fields(submitter)
    fields = submitter.submission.template_fields || submitter.submission.template&.fields || []
    fields.select do |f|
      f['submitter_uuid'] == submitter.uuid && f['readonly'] != true && !SKIP_TYPES.include?(f['type'])
    end
  rescue StandardError
    []
  end

  # Le compte de la barre du bas au premier affichage ; parcours.js le tient ensuite à jour d'après le formulaire.
  def remaining_count(submitter)
    own_fields(submitter).count { |f| f['required'] == true && submitter.values[f['uuid']].blank? }
  end

  # #1010 : le motif d'un refus, relu dans le journal de DocuSeal (évènement decline_form). Une ligne, 2 000 caractères
  # au plus ; rien = nil (la page se tait). Affiché comme texte, jamais en HTML.
  def decline_reason(submitter)
    event = submitter.submission_events.where(event_type: 'decline_form').order(:id).last
    reason = event&.data.to_h['reason'].to_s.squish
    reason.presence&.slice(0, 2000)
  rescue StandardError
    nil
  end

  # #1010 : le titre de l'arrivée, le même que celui de l'e-mail d'invitation : « X vous invite à signer « Document » ».
  def invite_title(sender, title)
    sender ? "#{sender} vous invite à signer « #{title} »" : "Vous êtes invité à signer « #{title} »"
  end

  # La signature écrite d'après le nom (comme Yousign) : seulement si chaque champ de signature accepte une signature
  # tapée. Un champ « dessinée seulement » ou « image seulement » garde la règle de DocuSeal.
  def typed_signature_text(submitter, configs)
    return nil if configs && configs[:with_typed_signature] == false

    name = submitter.name.to_s.squish
    return nil if name.empty?

    sign_fields = own_fields(submitter).select { |f| f['type'] == 'signature' }
    blocked = sign_fields.any? { |f| %w[drawn upload drawn_or_upload].include?(f.dig('preferences', 'format').to_s) }
    blocked ? nil : name
  rescue StandardError
    nil
  end

  # #1204 : les initiales d'un nom (« Marie Durand » -> « MD »), pour les pastilles des signataires. Rien = nil.
  def initials(name)
    parts = name.to_s.squish.split(/[\s\-]+/).reject(&:blank?)
    return nil if parts.empty?

    (parts.size == 1 ? parts.first[0, 2] : parts.first[0] + parts.last[0]).upcase
  end

  # #1204 : qui signe ce document, dans l'ordre, avec son état. LE NOM SEUL (jamais l'adresse ni le numéro des
  # autres) : ce que voit chaque signataire. me = ce signataire (« Vous »).
  def signers(submission, me)
    order = Array(submission.template_submitters).each_with_index.to_h { |s, i| [s['uuid'], i] }
    submission.submitters.sort_by { |s| order[s.uuid] || 99 }.map do |s|
      state = if s.id == me.id then :you
              elsif s.completed_at then :signed
              elsif s.declined_at then :declined
              else :waiting
              end
      name = s.name.to_s.squish.presence || (s.id == me.id ? 'Vous' : 'Un signataire')
      # #1223 : un approbateur se dit comme tel ; #1229 : un membre retiré (un autre a signé pour le groupe) n'attend plus.
      state = :withdrawn if state == :waiting && s.viewer?
      { name:, initials: initials(name) || '?', state:, approver: approver?(s) }
    end
  rescue StandardError
    []
  end

  # --- Le parcours posé par Lizont (#1222, #1223, #1229), lu dans les métadonnées du signataire ---

  def lizont_meta(submitter)
    submitter.respond_to?(:metadata) ? submitter.metadata.to_h : {}
  end

  def approver?(submitter)
    lizont_meta(submitter)['lizont_kind'] == 'approver'
  end

  # « Ce n'est pas moi qui signe » : seulement quand Lizont l'a permis pour cette demande.
  def delegation_on?(submitter)
    lizont_meta(submitter)['lizont_delegation'] == 'on' && !delegated?(submitter)
  end

  # Une place déjà déléguée une fois ne se délègue plus : le remplaçant s'adresse à l'expéditeur.
  def delegated?(submitter)
    lizont_meta(submitter)['lizont_delegated_from'].present?
  end

  # La demande en attente de Kevin : { 'name', 'at' } (jamais l'adresse montrée), sinon nil.
  def delegation_request(submitter)
    asked = lizont_meta(submitter)['lizont_delegation_request']
    asked.is_a?(Hash) && asked['name'].present? ? asked : nil
  end

  def delegation_refused?(submitter)
    lizont_meta(submitter)['lizont_delegation_refused_at'].present?
  end

  # « invalid » : la personne indiquée ne peut pas être retenue (déjà dans la demande, en copie…) ; sinon refusée par
  # l'expéditeur.
  def delegation_invalid?(submitter)
    lizont_meta(submitter)['lizont_delegation_refused_reason'] == 'invalid'
  end

  # Le groupe du signataire : « one » (un seul d'entre eux signe), « all », ou rien.
  def group(submitter)
    lizont_meta(submitter)['lizont_group'].to_s.presence
  end

  # Les uuid des AUTRES membres de son groupe « un seul suffit » (même étape posée par Lizont) : un signataire ne voit
  # jamais leurs valeurs (coordonnées) sur sa page, leurs cadres étant superposés aux siens.
  def group_mates(submitter)
    me = lizont_meta(submitter)
    return [] unless me['lizont_group'] == 'one' && me['lizont_step'].to_s.present?

    submitter.submission.submitters.reject { |s| s.id == submitter.id }
             .select { |s| lizont_meta(s)['lizont_step'].to_s == me['lizont_step'].to_s }.map(&:uuid)
  rescue StandardError
    []
  end

  # Les destinataires en copie : leurs NOMS seulement (Lizont n'envoie jamais leurs adresses à la page).
  def copies(submitter)
    lizont_meta(submitter)['lizont_copies'].to_s.split(' >> ').map(&:squish).reject(&:blank?).first(10)
  end
end
