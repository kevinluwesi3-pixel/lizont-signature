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

      render json: Templates::SerializeForApi.call(template)
    ensure
      tempfile&.close!
    end
  end
end
