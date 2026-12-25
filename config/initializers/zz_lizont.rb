# frozen_string_literal: true

# Lizont (#993). 1) La route de création d'un modèle par l'API (contrôleur Api::LizontTemplatesController).
# 2) Au démarrage du serveur : le jeton d'API du premier administrateur = LIZONT_API_TOKEN (Lizont le connaît : dérivé de
#    sa clé de service), et UN webhook vers LIZONT_WEBHOOK_URL qui porte LIZONT_WEBHOOK_SECRET (un secret à part : jamais
#    le jeton d'API) dans l'en-tête X-Lizont-Token ; un ancien webhook de Lizont vers une autre adresse est retiré.
#    Variables absentes, base pas prête ou erreur : rien n'est écrit, le serveur démarre quand même. Jamais un secret au
#    journal.

# 3) #1189, les preuves de signature : la lecture d'un envoi par l'API rend, pour chaque geste du signataire (lien de
#    l'e-mail ouvert, document vu, commencé, signé, refusé, code e-mail validé), l'adresse IP, le navigateur et la session
#    que DocuSeal garde déjà (SubmissionEvents.create_with_tracking_data) et met dans son journal d'audit ; l'image
#    officielle ne les rend pas (EVENT_DATA_KEYS). Lizont les montre dans l'onglet « Preuves » de la fiche.
# 4) #1189 : un horodatage tiers (RFC 3161) sur chaque PDF signé, si LIZONT_TSA_URL est posée (adresse http(s) d'un
#    serveur d'horodatage public) : DocuSeal sait le faire (TIMESTAMP_SERVER_URL_KEY), il lui manquait l'adresse.
LIZONT_PROOF_EVENTS = %w[open_email click_email view_form start_form complete_form decline_form email_verified
                         api_complete_form].freeze

Rails.application.config.to_prepare do
  next unless defined?(Submitters::SerializeForApi::EVENT_DATA_KEYS)

  keys = Submitters::SerializeForApi::EVENT_DATA_KEYS
  next if keys.dig('complete_form')&.include?('ip')

  merged = keys.merge(LIZONT_PROOF_EVENTS.to_h { |type| [type, ((keys[type] || []) + %w[ip ua sid]).uniq] }).freeze
  Submitters::SerializeForApi.send(:remove_const, :EVENT_DATA_KEYS)
  Submitters::SerializeForApi.const_set(:EVENT_DATA_KEYS, merged)
end

# 5) #1202 : la date posée par le moteur. La mention (« Lu et approuvé, le {{date}} », un texte verrouillé) s'écrit à
#    la française (23/12/2026) au moment de signer ; la date de signature (champ date verrouillé « {{date}} ») garde le
#    format du champ. Les deux dans le fuseau du compte, sauf un compte sans fuseau ou en UTC (le fuseau de
#    l'installation) : Paris, sinon une signature entre minuit et 1 h porterait la date de la veille.
module LizontMentionDate
  DATE_VARIABLE = /\{\{?date\}\}?/
  UTC_ZONES = %w[UTC Etc/UTC GMT Etc/GMT].freeze

  def self.zone(account)
    tz = account&.timezone.to_s
    tz.blank? || UTC_ZONES.include?(tz) ? 'Europe/Paris' : tz
  end

  def replace_default_variables(value, attrs, submission, with_time: false, field: nil)
    if with_time && value.is_a?(String) && field && value.match?(DATE_VARIABLE)
      tz = LizontMentionDate.zone(submission.account)
      value = if field['type'] == 'date'
                value.gsub(DATE_VARIABLE) { TimeUtils.current_date_value(field.dig('preferences', 'format'), tz) }
              else
                value.gsub(DATE_VARIABLE, Time.current.in_time_zone(tz).strftime('%d/%m/%Y'))
              end
    end

    super
  end
end

Rails.application.config.to_prepare do
  next unless defined?(Submitters::SubmitValues)
  next if Submitters::SubmitValues.singleton_class.ancestors.include?(LizontMentionDate)

  Submitters::SubmitValues.singleton_class.prepend(LizontMentionDate)
end

# 6) #1222 : la délégation de Lizont. LA règle du remplaçant côté page (miroir de NAME_FORBIDDEN et de delegateOf,
#    lib/signature/requests.ts et roles.ts : changer ensemble) ; les valeurs « remplir depuis » d'un remplaçant.
module LizontDelegation
  DOT = '[.\u3002\uFF0E\uFF61]'
  BAD_NAME = Regexp.new("[@/\\\\:<>]|[\\p{L}\\p{M}\\p{N}-]#{DOT}\\p{L}{2,}|\\d{1,3}(?:#{DOT}\\d{1,3}){3}", Regexp::IGNORECASE)

  module_function

  # Sur la copie des champs de CET envoi seulement (jamais le modèle partagé, jamais un autre signataire) : chaque champ
  # « remplir depuis » du signataire perd la valeur posée d'avance du délégant (default_value : le formulaire la
  # remettrait, form.vue, et elle partirait dans le PDF signé) ; ceux qui sont vidés (téléphone, société, adresse) ne
  # restent pas verrouillés, le remplaçant les écrit.
  #
  # Et TOUT ce qui a été posé pour le délégant sur la copie de l'envoi (une valeur posée par l'API du moteur, qui atterrit
  # dans le default_value du champ) : vidé et déverrouillé. Seul reste ce que Kevin a posé dans le modèle pour tous les
  # signataires (le default_value du modèle partagé, à l'identique).
  def unlock_cleared(submitter, fills)
    cleared = fills.select { |_, v| v == '' }.keys
    submission = submitter.submission
    shared = (submission.template&.fields || []).index_by { |f| f['uuid'] }
    fields = (submission.template_fields || submission.template&.fields || []).map(&:dup)
    changed = false
    fields.each do |f|
      next unless f['submitter_uuid'] == submitter.uuid

      if fills.key?(f['uuid'])
        f.delete('default_value')
        f.delete('readonly') if cleared.include?(f['uuid'])
        changed = true
      elsif personal_default?(f, shared)
        f.delete('default_value')
        f.delete('readonly')
        changed = true
      end
    end
    submission.update!(template_fields: fields) if changed
  end

  # Une valeur posée pour CE signataire sur la copie de l'envoi (différente de celle du modèle partagé).
  def personal_default?(field, shared)
    field['default_value'].present? && field['default_value'] != shared[field['uuid']]&.dig('default_value')
  end

  # Ce qu'une délégation acceptée videra (hors « remplir depuis », que Lizont nomme lui-même) : les champs du délégant qui
  # portent une valeur posée pour lui ou déjà tapée. Leurs NOMS seulement, pour la carte « Accepter la délégation ».
  def cleared_labels(submitter)
    submission = submitter.submission
    shared = (submission.template&.fields || []).index_by { |f| f['uuid'] }
    values = submitter.values || {}
    (submission.template_fields || submission.template&.fields || [])
      .select { |f| f['submitter_uuid'] == submitter.uuid && f.dig('preferences', 'lizont_fill').blank? }
      .select { |f| personal_default?(f, shared) || values[f['uuid']].present? }
      .map { |f| (f['title'].presence || f['name'].presence || 'Champ').to_s.squish.first(80) }.uniq.first(10)
  rescue StandardError
    []
  end

  def bad_name?(name)
    name.to_s.unicode_normalize(:nfkc).match?(BAD_NAME)
  end

  # Les champs « remplir depuis » du signataire : son nom et son adresse pour le remplaçant ; téléphone, société et
  # adresse postale (lus sur la fiche du délégant) vidés. Aucune autre valeur du délégant ne reste.
  def fill_values(submitter, name:, email:)
    fields = submitter.submission.template_fields || submitter.template&.fields || []
    fields.each_with_object({}) do |field, acc|
      next if field['submitter_uuid'] != submitter.uuid

      case field.dig('preferences', 'lizont_fill')
      when 'name' then acc[field['uuid']] = name
      when 'email' then acc[field['uuid']] = email
      when 'phone', 'company', 'address' then acc[field['uuid']] = ''
      end
    end
  end
end

Rails.application.routes.prepend do
  # #1222 : la délégation NATIVE de DocuSeal change le signataire et l'invite elle-même, sans l'accord de Kevin :
  # fermée (404). Celle de Lizont passe par /lizont/s/:slug/delegation, puis par le clic de Kevin.
  post 's/:submit_form_slug/delegate', to: ->(_env) { [404, { 'content-type' => 'text/plain' }, ['Not found']] }
  namespace :api, defaults: { format: :json } do
    get 'lizont/capabilities', to: 'lizont_submitters#capabilities'
    post 'lizont/templates', to: 'lizont_templates#create'
    # #1222, #1229 : la délégation tranchée par Kevin, le retrait d'un membre d'un groupe « un seul suffit ».
    post 'lizont/submitters/:id/delegation', to: 'lizont_submitters#delegation'
    post 'lizont/submitters/:id/withdraw', to: 'lizont_submitters#withdraw'
  end
  # #1222 : « Ce n'est pas moi qui signe », depuis la page du signataire (le lien fait foi, comme pour Refuser).
  post 'lizont/s/:slug/delegation', to: 'lizont_delegations#create', as: :lizont_delegation
end

Rails.application.config.after_initialize do
  token = ENV['LIZONT_API_TOKEN'].to_s
  webhook_url = ENV['LIZONT_WEBHOOK_URL'].to_s
  webhook_secret = ENV['LIZONT_WEBHOOK_SECRET'].to_s
  next if token.length < 32
  next unless defined?(Puma) || ENV['LIZONT_SETUP_ANYWAY'] == '1'

  begin
    next unless ActiveRecord::Base.connection.data_source_exists?('access_tokens')

    user = User.active.admins.order(:id).first
    next unless user

    sha256 = Digest::SHA256.hexdigest(token)
    access_token = user.access_token || user.build_access_token
    if !access_token.persisted? || access_token.sha256 != sha256
      access_token.token = token
      access_token.save!
      Rails.logger.info('lizont: jeton d\'API posé')
    end

    if webhook_url.start_with?('https://') && webhook_secret.length >= 32
      events = %w[form.viewed form.started form.completed form.declined submission.completed submission.expired]
      hooks = WebhookUrl.where(account_id: user.account_id).to_a
      # Les webhooks de Lizont (reconnus à leur en-tête) vers une autre adresse : retirés.
      hooks.select { |w| w.url != webhook_url && w.secret.is_a?(Hash) && w.secret.key?('X-Lizont-Token') }.each(&:destroy!)
      hook = hooks.detect { |w| w.url == webhook_url && !w.destroyed? } || WebhookUrl.new(account_id: user.account_id, url: webhook_url)
      wanted = { 'X-Lizont-Token' => webhook_secret }
      if !hook.persisted? || hook.events.sort != events.sort || hook.secret != wanted
        hook.events = events
        hook.secret = wanted
        hook.save!
        Rails.logger.info('lizont: webhook vers Lizont posé')
      end
    end
    tsa = ENV['LIZONT_TSA_URL'].to_s
    if tsa.match?(%r{\Ahttps?://[^\s]+\z}) && tsa.length <= 300
      stamp = EncryptedConfig.find_or_initialize_by(account_id: user.account_id, key: EncryptedConfig::TIMESTAMP_SERVER_URL_KEY)
      if stamp.value != tsa
        stamp.value = tsa
        stamp.save!
        Rails.logger.info('lizont: horodatage posé')
      end
    end
  rescue StandardError => e
    Rails.logger.warn("lizont: réglage sauté (#{e.class})")
  end
end
