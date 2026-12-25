# frozen_string_literal: true

# Lizont (#993) : créer un modèle DocuSeal depuis un PDF avec le jeton d'API. Même chemin que l'envoi d'un fichier par
# l'interface (TemplatesUploadsController#create) : pièces jointes, champs de formulaire du PDF détectés, schéma ; rend
# le modèle comme GET /api/templates/:id. Le PDF arrive en base64 (25 Mo au plus) ; rien d'autre n'est accepté.
module Api
  class LizontTemplatesController < ApiBaseController
    MAX_BYTES = 25.megabytes

    def create
      template = Template.new(account: current_account, author: current_user)
      authorize!(:create, template)

      encoded = params.require(:file).to_s
      raise Params::BaseValidator::InvalidParameterError, 'File too large' if encoded.bytesize > (MAX_BYTES * 4 / 3) + 4

      data =
        begin
          Base64.strict_decode64(encoded.delete("\n"))
        rescue ArgumentError
          return render json: { error: 'Invalid base64' }, status: :unprocessable_content
        end
      raise Params::BaseValidator::InvalidParameterError, 'Not a PDF' unless data.start_with?('%PDF-')

      name = params[:name].to_s.squish.presence || 'Document'
      name = name.first(120)
      # Lizont (#1207, envoi groupé, sixième relecture) : avec `clean_info`, un PDF NEUF, en liste blanche. HexaPDF
      # crée un document vide et n'y recopie que les pages, et de chaque page seulement /Contents, /Resources, /MediaBox,
      # /CropBox et /Rotate : ni annotation (liens compris), ni formulaire, ni arbre de structure, ni /Names (fichiers
      # joints, JavaScript, destinations), ni /OpenAction, /Outlines, /Metadata, /PieceInfo, /AA ; le dictionnaire Info
      # vaut { Title: name }. Les /Metadata, /PieceInfo, /AA et /OC de tout ce qui est recopié partent aussi (parcours
      # récursif, dictionnaires directs compris). Refusé
      # (422, rien n'est créé) : un PDF qui porte un formulaire avec au moins un champ, même vide (`pdf_has_form` : les
      # champs de DocuSeal se posent par-dessus ; l'app dit d'exporter le PDF à plat), et un PDF illisible
      # (`pdf_not_cleaned`). La réponse porte `cleaned: true` et le nombre de pages : sans cet accusé, Lizont n'envoie rien.
      cleaned = false
      pages_count = nil
      if ActiveModel::Type::Boolean.new.cast(params[:clean_info])
        refusal = nil
        begin
          source = HexaPDF::Document.new(io: StringIO.new(data))
          form = source.catalog[:AcroForm]
          fields = form.is_a?(HexaPDF::Dictionary) ? Array(form[:Fields]&.to_a) : []
          if fields.any?
            refusal = 'pdf_has_form'
          else
            target = HexaPDF::Document.new
            source.pages.each do |page|
              copy = target.pages.add
              copy[:MediaBox] = target.import(page.box(:media).value)
              crop = page[:CropBox]
              copy[:CropBox] = target.import(crop) if crop
              copy[:Rotate] = page[:Rotate] if page[:Rotate]
              copy[:Resources] = target.import(page[:Resources]) if page[:Resources]
              copy[:Contents] = target.import(page[:Contents]) if page[:Contents]
            end
            # Tout ce qui est recopié, objets indirects ET dictionnaires directs (/Resources, /Properties, formes, images),
            # parcouru en entier : ni /Metadata, ni /PieceInfo, ni /AA, ni /OC (le contenu optionnel ne garde pas de
            # calque nommé) ; un calque (/OCG) restant perd son nom.
            seen = {}.compare_by_identity
            scrub = lambda do |node|
              case node
              when HexaPDF::Dictionary
                next if seen[node]

                seen[node] = true
                %i[Metadata PieceInfo AA OC].each { |key| node.delete(key) }
                node[:Name] = 'Calque' if node[:Type] == :OCG
                node.value.each_value { |child| scrub.call(child) }
              when Hash
                next if seen[node]

                seen[node] = true
                %i[Metadata PieceInfo AA OC].each { |key| node.delete(key) }
                node[:Name] = 'Calque' if node[:Type] == :OCG
                node.each_value { |child| scrub.call(child) }
              when HexaPDF::PDFArray
                node.value.each { |child| scrub.call(child) }
              when Array
                node.each { |child| scrub.call(child) }
              end
            end
            target.each(only_loaded: false) { |obj| scrub.call(obj) }
            target.trailer.info[:Title] = name
            out = StringIO.new(''.b)
            target.write(out, validate: false, update_fields: false)
            data = out.string
            pages_count = target.pages.count
            cleaned = true
          end
        rescue StandardError
          refusal = 'pdf_not_cleaned'
        end
        return render json: { error: refusal }, status: :unprocessable_content if refusal
      end

      tempfile = Tempfile.new(['lizont', '.pdf'])
      tempfile.binmode
      tempfile.write(data)
      tempfile.rewind
      file = ActionDispatch::Http::UploadedFile.new(tempfile:, filename: "#{name.tr('/', '-')}.pdf",
                                                    type: 'application/pdf')

      template.folder = TemplateFolders.find_or_create_by_name(current_user, params[:folder_name].presence || 'Lizont')
      template.name = name
      template.external_id = params[:external_id].to_s.first(200).presence
      Templates.maybe_assign_access(template)
      template.save!

      begin
        documents, = Templates::CreateAttachments.call(template, { files: [file] }, extract_fields: true)
      rescue Templates::CreateAttachments::PdfEncrypted
        # Un PDF chiffré : pas de modèle vide laissé derrière.
        template.destroy
        return render json: { error: 'PDF encrypted' }, status: :unprocessable_content
      end
      schema = documents.map { |doc| { attachment_uuid: doc.uuid, name: FilenameUtils.basename(doc.blob[:filename]) } }
      template.fields = Templates::ProcessDocument.normalize_attachment_fields(template, documents) if template.fields.blank?
      template.update!(schema:)

      WebhookUrls.enqueue_events(template, 'template.created')
      SearchEntries.enqueue_reindex(template)

      render json: Templates::SerializeForApi.call(template).merge(cleaned ? { cleaned: true, pages: pages_count } : {})
    ensure
      tempfile&.close!
    end
  end
end
