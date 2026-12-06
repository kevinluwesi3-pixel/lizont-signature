# frozen_string_literal: true

# Lizont (#993). 1) La route de création d'un modèle par l'API (contrôleur Api::LizontTemplatesController).
# 2) Au démarrage du serveur : le jeton d'API du premier administrateur = LIZONT_API_TOKEN (Lizont le connaît : dérivé de
#    sa clé de service), et UN webhook vers LIZONT_WEBHOOK_URL qui porte LIZONT_WEBHOOK_SECRET (un secret à part : jamais
#    le jeton d'API) dans l'en-tête X-Lizont-Token ; un ancien webhook de Lizont vers une autre adresse est retiré.
#    Variables absentes, base pas prête ou erreur : rien n'est écrit, le serveur démarre quand même. Jamais un secret au
#    journal.

Rails.application.routes.prepend do
  namespace :api, defaults: { format: :json } do
    post 'lizont/templates', to: 'lizont_templates#create'
  end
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
  rescue StandardError => e
    Rails.logger.warn("lizont: réglage sauté (#{e.class})")
  end
end
