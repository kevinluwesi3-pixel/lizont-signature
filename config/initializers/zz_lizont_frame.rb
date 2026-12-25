# frozen_string_literal: true

# Lizont (#1312) : le cadre de Lizont autour de chaque signature du PDF signé. Un filet fin sur le cadre même, et dans
# son bas (jamais en dehors : rien ne recouvre le texte du contrat), une petite bande : un code QR vers
# https://lizont.com/verifier (suivi de l'identifiant court, rien d'autre), « Signé électroniquement avec Lizont », le nom du signataire (celui posé par l'expéditeur), la date et l'heure (fuseau du
# compte), et l'identifiant court du document. JAMAIS d'adresse e-mail, ni dans le cadre ni dans le code.
# Il se pose dans Submissions::GenerateResultAttachments, juste après les champs et AVANT la signature numérique du
# PDF (build_pdf_attachment) : la signature, l'empreinte et l'horodatage couvrent donc le cadre ; le journal de
# preuves (un autre PDF) ne change pas. La ligne native de DocuSeal (with_signature_id, qui écrit l'e-mail) est forcée
# éteinte ici. Gris neutres, comme l'encre : aucun violet dans le document.
# Le code QR vient de rqrcode (licence MIT), déjà dans l'image. Si le cadre ne peut pas se dessiner, la signature se
# fait quand même sans lui (rien ne doit empêcher de signer) et l'erreur part au journal.
require 'rqrcode'

module LizontSignatureFrame
  VERIFY_URL = 'https://lizont.com/verifier'
  INK = 0.35
  LINE = 0.62
  QR_SIDE = 28.35

  # L'identifiant court du document : le début de l'identifiant que DocuSeal donne au document (empreinte du lien de la
  # demande), le même pour tous les signataires d'une demande.
  def self.short_id(submission)
    Digest::MD5.hexdigest(submission.slug).upcase[0, 8]
  end

  def self.stamp(submitter)
    zone = submitter.account.timezone.presence || 'Europe/Paris'
    time = (submitter.completed_at || Time.current).in_time_zone(zone)

    time.strftime('%d/%m/%Y à %H:%M')
  end

  # Les cadres de signature de ce signataire, avec leur mise en page : la bande (QR et lignes) se pose TOUJOURS à
  # l'intérieur du cadre, en bas ; la signature se réduit dans l'espace restant au-dessus. Trop petit pour trois lignes
  # lisibles (5 pt) : le QR et l'identifiant sur une ligne.
  def self.plan(submitter, pdfs_index)
    submission = submitter.submission
    fields = submission.template_fields || submission.template.fields
    plans = []

    fields.each do |field|
      next unless field['type'] == 'signature' && field['submitter_uuid'] == submitter.uuid
      next if submitter.values[field['uuid']].blank?

      field.fetch('areas', []).each do |area|
        page = pdfs_index[area['attachment_uuid']]&.pages&.[](area['page'])

        next if page.nil? || area['h'].to_f <= 0

        height = page.box.height
        unit = [page.box.width, height].min / 595.0
        ah = area['h'].to_f * height
        pad = 1.8 * unit
        fs = 5.0 * unit
        lead = fs * 1.24
        text3 = (3 * lead) + (2 * pad)
        aw = area['w'].to_f * page.box.width
        # Le code QR fait toujours 10 mm de côté (28,35 pt), quelle que soit la taille de la page, ou il n'est pas posé :
        # il faut la place dans le cadre, en hauteur (la moitié du cadre au plus) ET en largeur (le QR et les lignes à
        # côté) ; sinon le texte seul, trois lignes si elles tiennent, une ligne sinon.
        qr_side = QR_SIDE
        qr = qr_side + (2 * pad) <= ah * 0.5 && qr_side + (3 * pad) + (100 * unit) <= aw
        compact = !qr && text3 > ah * 0.5

        if qr
          band = qr_side + (2 * pad)
        elsif compact
          fs = [5.0 * unit, (ah * 0.3) / 1.24].min
          lead = fs * 1.24
          band = lead + (2 * pad)
        else
          band = text3
        end

        plans << { area:, page:, orig_h: area['h'], band:, band_frac: band / height, pad:, fs:, lead:, unit:, compact:, qr: }
      end
    end

    plans
  end

  # Les préférences des champs de signature de ce signataire (pour éteindre la ligne native le temps du dessin).
  def self.signature_prefs(submitter)
    submission = submitter.submission
    fields = submission.template_fields || submission.template.fields

    fields.filter_map do |field|
      field['preferences'] if field['type'] == 'signature' && field['submitter_uuid'] == submitter.uuid && field['preferences'].is_a?(Hash)
    end
  end

  def self.draw(submitter, plans)
    return if plans.empty?

    submission = submitter.submission
    id = short_id(submission)
    name = submitter.name.to_s.strip.presence || 'Signataire'
    full_lines = ['Signé électroniquement avec Lizont', "#{name} · #{stamp(submitter)}", "Document #{id} · lizont.com/verifier"]
    qr = RQRCode::QRCode.new("#{VERIFY_URL}?id=#{id}", level: :m)
    font_name = Submissions::GenerateResultAttachments::FONT_NAME

    plans.each do |plan|
      frame(plan, plan[:compact] ? ["Document #{id} · lizont.com/verifier"] : full_lines, qr, font_name)
    end
  end

  def self.frame(plan, lines, qr, font_name)
    page = plan[:page]
    area = plan[:area]
    width = page.box.width
    height = page.box.height
    unit = plan[:unit]
    pad = plan[:pad]
    fs = plan[:fs]
    lead = plan[:lead]
    x = area['x'] * width
    w = area['w'] * width
    top = height - (area['y'] * height)
    bottom = top - (plan[:orig_h] * height)
    band_top = bottom + plan[:band] - pad
    canvas = page.canvas(type: :overlay)
    text_x = x + pad

    canvas.save_graphics_state do
      # Le filet suit exactement le cadre de signature : rien ne déborde sur le texte du contrat.
      inset = 0.25 * unit
      canvas.stroke_color(LINE).line_width(0.5 * unit)
      canvas.rectangle(x + inset, bottom + inset, w - (2 * inset), (plan[:orig_h] * height) - (2 * inset)).stroke

      if plan[:qr]
        # Le code QR, en modules pleins (vectoriel, net à l'impression), 10 mm de côté.
        size = plan[:band] - (2 * pad)
        count = qr.modules.size
        cell = size / count
        canvas.fill_color(0.15)
        qr.modules.each_with_index do |row, r|
          row.each_with_index do |dark, c|
            next unless dark

            canvas.rectangle(x + pad + (c * cell), band_top - ((r + 1) * cell), cell + 0.01, cell + 0.01)
          end
        end
        canvas.fill
        text_x = x + pad + size + (2.5 * unit)
      end

      # Les lignes, centrées dans la hauteur de la bande.
      text_h = lines.size * lead
      first = band_top - (((plan[:band] - (2 * pad)) - text_h) / 2)
      canvas.fill_color(INK).font(font_name, size: fs)
      lines.each_with_index do |text, i|
        canvas.text(text, at: [text_x, first - ((i + 1) * lead) + (fs * 0.3)])
      end
    end
  end

  module Engine
    def fill_submitter_fields(submitter, account, pdfs_index, **opts)
      plans =
        begin
          LizontSignatureFrame.plan(submitter, pdfs_index)
        rescue StandardError => e
          Rails.logger.error("lizont frame: #{e.class}: #{e.message}")
          []
        end

      # JAMAIS l'adresse e-mail du signataire dans le PDF : la ligne native de DocuSeal l'écrit par trois chemins (le
      # réglage du compte, la préférence du champ, la raison de signature). Le réglage est forcé éteint, la préférence
      # des champs de signature de ce signataire aussi, et l'adresse est retirée de l'objet le temps du dessin (une
      # raison de signature reste, sans adresse). Tout est rendu tel quel après, rien n'est enregistré.
      email = submitter.email
      prefs = LizontSignatureFrame.signature_prefs(submitter)
      saved = prefs.select { |pref| pref.key?('with_signature_id') }.map { |pref| [pref, pref['with_signature_id']] }
      saved.each { |pref, _| pref['with_signature_id'] = false }

      begin
        submitter.email = nil
        # La signature se dessine au-dessus de la bande : le cadre est raccourci le temps du dessin, puis toujours rendu.
        plans.each { |plan| plan[:area]['h'] = plan[:orig_h] - plan[:band_frac] }
        result = super(submitter, account, pdfs_index, **opts.merge(with_signature_id: false))
      ensure
        submitter.email = email
        submitter.clear_attribute_changes([:email])
        saved.each { |pref, value| pref['with_signature_id'] = value }
        plans.each { |plan| plan[:area]['h'] = plan[:orig_h] }
      end

      begin
        LizontSignatureFrame.draw(submitter, plans)
      rescue StandardError => e
        Rails.logger.error("lizont frame: #{e.class}: #{e.message}")
      end

      result
    end
  end
end

if defined?(Rails)
  Rails.application.config.to_prepare do
    next unless defined?(Submissions::GenerateResultAttachments)
    next if Submissions::GenerateResultAttachments.singleton_class.ancestors.include?(LizontSignatureFrame::Engine)

    Submissions::GenerateResultAttachments.singleton_class.prepend(LizontSignatureFrame::Engine)
  end
end
