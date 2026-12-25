# Lizont (#1218) : la règle du laissez-passer et de la session (zz_lizont_identity.rb), sans Rails. Le laissez-passer
# attendu est calculé par Lizont (lib/signature/levels.ts, identityPass) et donné en argument : les deux côtés doivent
# rendre la même chaîne.
# ruby identite_test.rb <zz_lizont_identity.rb> <laissez-passer de Lizont pour secret « secret », lien « abcd1234 », 1800000000>
load ARGV[0] || File.expand_path('../config/initializers/zz_lizont_identity.rb', __dir__)
bad = 0
check = lambda do |ok, what|
  bad += 1 unless ok
  puts "#{ok ? 'ok ' : 'NON'} #{what}"
end
from_ts = ARGV[1].to_s
mine = "v1.#{1_800_000_600}.#{LizontIdentity.pass_signature(LizontIdentity.pass_key('secret'), 'abcd1234', 1_800_000_600)}"
check.call(from_ts.empty? || from_ts == mine, 'le même laissez-passer que Lizont')
check.call(LizontIdentity.pass_valid?('secret', 'abcd1234', mine, 1_800_000_000), 'valable pour ce lien')
check.call(!LizontIdentity.pass_valid?('secret', 'autre1234', mine, 1_800_000_000), 'refusé pour un autre lien')
check.call(!LizontIdentity.pass_valid?('autre-secret', 'abcd1234', mine, 1_800_000_000), 'refusé avec un autre secret')
check.call(!LizontIdentity.pass_valid?('secret', 'abcd1234', mine, 1_800_000_601), 'refusé une fois passé')
check.call(!LizontIdentity.pass_valid?('secret', 'abcd1234', mine, 1_799_990_000), 'refusé s\'il dure plus de dix minutes')
check.call(!LizontIdentity.pass_valid?('secret', 'abcd1234', "#{mine}x", 1_800_000_000), 'refusé s\'il est retouché')

Sub = Struct.new(:slug, :email, :metadata)
marc = Sub.new('abcd1234', 'Marc@Exemple.test', { 'lizont_level' => 'email_code' })
check.call(LizontIdentity.required?(marc), 'Renforcé demande le code')
check.call(!LizontIdentity.required?(Sub.new('x', 'a@b.c', { 'lizont_level' => 'simple' })), 'Simple ne demande rien')
check.call(!LizontIdentity.required?(Sub.new('x', 'a@b.c', {})), 'sans niveau, rien')
check.call(LizontIdentity.required?(Sub.new('x', 'a@b.c', { 'lizont_level' => 'sms_code' })), 'un niveau à venir demande aussi')
v = LizontIdentity.session_value(marc, 1_800_000_000)
check.call(LizontIdentity.session_valid?(v, marc, 1_800_000_000 + 3600), 'la session tient une heure plus tard')
check.call(LizontIdentity.session_valid?(v.to_json, marc, 1_800_000_000), 'la session relue en JSON')
check.call(!LizontIdentity.session_valid?(v, marc, 1_800_000_000 + 12 * 3600), 'pas au-delà de 12 h')
check.call(!LizontIdentity.session_valid?(v, Sub.new('autre1234', marc.email, marc.metadata), 1_800_000_000), 'pas pour un autre lien')
check.call(!LizontIdentity.session_valid?(v, Sub.new(marc.slug, 'julie@exemple.test', marc.metadata), 1_800_000_000), 'pas après une délégation (autre adresse)')
check.call(!LizontIdentity.session_valid?(nil, marc, 1_800_000_000), 'pas sans cookie')

st = ->(step, status, body) { LizontIdentity.page_state(step, { status:, body: }) }
check.call(st.call('start', 200, {}) == ['sent', nil], 'envoyé')
check.call(st.call('start', 429, { 'error' => 'too_soon', 'retry_in' => 18 }) == ['wait', 18], 'trop tôt, 18 s')
check.call(st.call('check', 422, { 'error' => 'wrong_code', 'remaining' => 4 }) == ['wrong', 4], 'faux, 4 essais')
check.call(st.call('check', 429, { 'error' => 'too_many_tries' }) == ['tries', nil], 'plus d\'essai')
check.call(st.call('check', 410, { 'error' => 'code_expired' }) == ['expired', nil], 'expiré')
check.call(st.call('start', 503, {}) == ['error', nil], 'Lizont injoignable')
ENV['LIZONT_WEBHOOK_URL'] = 'https://lizont.vercel.app/api/signature/webhook'
check.call(LizontIdentity.endpoint == 'https://lizont.vercel.app/api/signature/identity', "l'adresse de Lizont tirée du webhook")
ENV['LIZONT_WEBHOOK_URL'] = 'http://lizont.vercel.app/api/signature/webhook'
check.call(LizontIdentity.endpoint.nil?, 'jamais en http hors banc')

# Plus rien à signer : la porte ne retient ni un signé ni un retiré.
Done = Struct.new(:slug, :email, :metadata, :completed_at, :submission, :viewer) do
  def viewer? = viewer
end
Subm = Struct.new(:completed_at)
check.call(LizontIdentity.finished?(Done.new('a', 'a@b.c', marc.metadata, Time.now, Subm.new(nil), false)), 'signé : plus de porte')
check.call(LizontIdentity.finished?(Done.new('a', 'a@b.c', marc.metadata, nil, Subm.new(Time.now), false)), 'envoi fini : plus de porte')
check.call(!LizontIdentity.finished?(Done.new('a', 'a@b.c', marc.metadata, nil, Subm.new(nil), false)), 'pas signé : la porte reste')
check.call(LizontIdentity.withdrawn?(Done.new('a', 'a@b.c', marc.metadata, nil, Subm.new(nil), true)), 'retiré de son groupe')
check.call(LizontIdentity.not_required?({ status: 409, body: { 'error' => 'not_required' } }), 'Lizont ne demande plus rien')
ENV.delete('LIZONT_WEBHOOK_URL')
ENV['RAILS_ENV'] = 'production'
ENV['LIZONT_IDENTITY_URL'] = 'http://lizont.example/api/signature/identity'
check.call(LizontIdentity.endpoint.nil?, 'LIZONT_IDENTITY_URL en http refusée en production')
ENV['LIZONT_IDENTITY_URL'] = 'http://host.lima.internal:3518/api/signature/identity'
check.call(LizontIdentity.endpoint.nil?, 'même la machine, sans LIZONT_BANC')
ENV['LIZONT_BANC'] = '1'
check.call(!LizontIdentity.endpoint.nil?, 'le banc local en http (LIZONT_BANC=1, hôte de la machine)')
ENV['LIZONT_IDENTITY_URL'] = 'http://lizont.example/api/signature/identity'
check.call(LizontIdentity.endpoint.nil?, 'LIZONT_BANC ne vaut que pour la machine')
ENV['LIZONT_IDENTITY_URL'] = 'https://lizont.example/api/signature/identity'
ENV['LIZONT_WEBHOOK_SECRET'] = 'court'
check.call(!LizontIdentity.ready?, 'pas prête sans secret de 32 caractères')
ENV['LIZONT_WEBHOOK_SECRET'] = 'x' * 32
check.call(LizontIdentity.ready?, 'prête : adresse https et secret')
ENV.delete('LIZONT_IDENTITY_URL')
check.call(!LizontIdentity.ready?, 'pas prête sans adresse')

# La page sans session d'un signataire qui vérifie : jamais le document, jamais coincé.
lp = ->(**k) { LizontIdentity.locked_page(**{ required: true, verified: false, withdrawn: false, finished: false }.merge(k)) }
check.call(lp.call.nil?, 'pas signé, sans session : la porte (le code)')
check.call(lp.call(finished: true) == 'lizont/signed_locked', 'signé, sans session : « C\'est signé », ni vignette ni bouton')
check.call(lp.call(withdrawn: true) == 'lizont/withdrawn', 'retiré, sans session : « plus rien à signer »')
check.call(lp.call(withdrawn: true, finished: true) == 'lizont/withdrawn', 'retiré, envoi fini : « plus rien à signer »')
check.call(lp.call(finished: true, verified: true).nil?, 'signé, AVEC session : la vraie page de fin')
check.call(lp.call(required: false, finished: true).nil?, 'Simple : rien ne change')
exit(bad.zero? ? 0 : 1)
