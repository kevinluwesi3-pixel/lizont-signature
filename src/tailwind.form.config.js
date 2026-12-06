// Lizont (#1010) : la configuration Tailwind du paquet « form » (pages du signataire), copie de celle de DocuSeal 3.4.1
// avec le thème daisyUI de Lizont : les composants de DocuSeal que la page garde (champs texte, date, cases, fenêtre
// « Refuser de signer ») prennent l'encre, le blanc et les filets des e-mails de signature (apps/web/lib/signature/
// mail-tokens.ts) dès la compilation, sans surcharge. Le paquet de l'administration (tailwind.config.js) ne change pas.
const baseConfigs = require('./tailwind.config.js')

module.exports = {
  ...baseConfigs,
  daisyui: {
    themes: [
      {
        docuseal: {
          'color-scheme': 'light',
          primary: '#7C3AED',
          'primary-content': '#FFFFFF',
          secondary: '#E8E7EC',
          accent: '#7C3AED',
          neutral: '#1D1C22',
          'neutral-content': '#FFFFFF',
          'base-100': '#FFFFFF',
          'base-200': '#F6F6F8',
          'base-300': '#E8E7EC',
          'base-content': '#1D1C22',
          error: '#D9122C',
          '--rounded-box': '14px',
          '--rounded-btn': '8px',
          '--rounded-badge': '999px',
          '--tab-border': '1px',
          '--tab-radius': '8px',
          '--btn-text-case': 'none',
          '--animation-btn': '0',
          '--animation-input': '0'
        }
      }
    ]
  },
  content: [
    './app/javascript/submission_form/**/*.vue',
    './app/views/submit_form/**/*.erb',
    './app/views/start_form/**/*.erb',
    './app/views/lizont/**/*.erb',
    './app/views/shared/_html_modal.html.erb',
    './app/views/shared/_button_title.html.erb',
    './app/views/shared/_attribution.html.erb',
    './app/views/scripts/_autosize_field.html.erb',
    './app/views/send_submission_email/**/*.erb'
  ]
}
