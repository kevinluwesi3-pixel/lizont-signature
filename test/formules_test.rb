# Lizont (#1224) : les cas partagés des champs calculés (apps/ios/PlannerTests/Fixtures/signature_formules.json) joués
# contre zz_lizont_formulas.rb, dans l image 3.4.1 (le Ruby et BigDecimal de DocuSeal). Hors de l image construite.
# ruby formules_test.rb <zz_lizont_formulas.rb> <signature_formules.json>
require 'json'
load ARGV[0] || '/tmp/w/zz_lizont_formulas.rb'
data = JSON.parse(File.read(ARGV[1] || '/tmp/w/signature_formules.json'))
bad = 0
data['cases'].each do |c|
  # Les champs cachés sont retirés AVANT de juger la plage (comme lizont_judge_range! du moteur).
  values = c['values'].each_with_index.to_h { |v, i| ["u#{i}", v] }.except(*(c['hidden'] || []).map { |i| "u#{i}" })
  got = LizontFormulas.cents(c['text'], values)
  ok = got == c['cents']; bad += 1 unless ok
  puts "#{ok ? 'ok ' : 'NON'} #{c['name']} : #{got} (attendu #{c['cents']})"
end
data['numbers'].each do |(input, want)|
  m = LizontFormulas::VALUE.match(input.gsub(/[[:space:]]/, ''))
  got = m ? "#{m[1]}#{m[2]}#{m[3] ? ".#{m[3]}" : ''}" : nil
  ok = got == want; bad += 1 unless ok
  puts "#{ok ? 'ok ' : 'NON'} nombre #{input.inspect} -> #{got.inspect}"
end
['system("ls")', '1 + `ls`', '{{u0}} ** 2', '2 + (3', '4 / 0', 'Math.sqrt(4)', 'today() + 1', 'foo(1) + 1'].each do |f|
  got = LizontFormulas.evaluate(f, { 'u0' => '3' }); ok = got == 0; bad += 1 unless ok
  puts "#{ok ? 'ok ' : 'NON'} refusé #{f} -> #{got}"
end
{ 'deep minus' => '-' * 399 + '1', 'deep parens' => '(' * 199 + '1' + ')' * 199 }.each { |k, f| puts "#{k} -> #{LizontFormulas.evaluate(f, {}).inspect}" }
ht = '(' + (['({{q}} * {{p}})'] * 20).join(' + ') + ')'
r = LizontFormulas.evaluate("#{ht} + (#{ht} * 20 / 100)", { 'q' => '2', 'p' => '10' })
ok = r == 480; bad += 1 unless ok
puts "#{ok ? 'ok ' : 'NON'} HT + TVA sur 20 lignes (sous la borne) -> #{r.inspect}"
exit(bad.zero? ? 0 : 1)
