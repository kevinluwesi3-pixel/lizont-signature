// Lizont (#1202) : l'encre de la page du signataire, partagée par la signature (signature_step.vue) et les initiales
// (initials_step.vue). Une bibliothèque d'écritures libres hébergées chez nous (public/lizont/fonts, licences dans
// fonts/licences : SIL OFL 1.1, Apache 2.0 pour Homemade Apple), jamais un appel à Google ; une seule couleur d'encre,
// un bleu nuit de stylo plutôt que le noir pur ; le choix d'écriture gardé dans le navigateur du signataire.

// La couleur vient du jeton --lz-pen (public/lizont/signature.tokens.css) ; à défaut, l'encre du texte de la page.
export function inkColor () {
  const root = getComputedStyle(document.documentElement).getPropertyValue('--lz-pen').trim()

  return root || getComputedStyle(document.body).color
}

// Le sous-ensemble « latin » couvre les accents du français (é, è, ç, œ…) ; « ext » ajoute le reste de l'alphabet latin.
const LATIN = 'U+0000-00FF, U+0131, U+0152-0153, U+02BB-02BC, U+02C6, U+02DA, U+02DC, U+0304, U+0308, U+0329, U+2000-206F, U+20AC, U+2122, U+2191, U+2193, U+2212, U+2215, U+FEFF, U+FFFD'
const LATIN_EXT = 'U+0100-02BA, U+02BD-02C5, U+02C7-02CC, U+02CE-02D7, U+02DD-02FF, U+1D00-1DBF, U+1E00-1E9F, U+1EF2-1EFF, U+2020, U+20A0-20AB, U+20AD-20C0, U+2113, U+2C60-2C7F, U+A720-A7FF'

// size : la taille de départ dans le pavé (px CSS), réduite jusqu'à tenir ; les écritures n'ont pas la même hauteur.
export const SIGNATURE_FONTS = [
  { key: 'dancing-script', family: 'Lizont Dancing Script', label: 'Classique', size: 46, ext: true },
  { key: 'caveat', family: 'Lizont Caveat', label: 'Manuscrite', size: 54, ext: true },
  { key: 'great-vibes', family: 'Lizont Great Vibes', label: 'Élégante', size: 50, ext: true },
  { key: 'sacramento', family: 'Lizont Sacramento', label: 'Fine', size: 60, ext: true },
  { key: 'homemade-apple', family: 'Lizont Homemade Apple', label: 'Spontanée', size: 34, ext: false },
  { key: 'mrs-saint-delafield', family: 'Lizont Mrs Saint Delafield', label: 'Calligraphiée', size: 62, ext: true }
]

const STORE_KEY = 'lz-sig-font'
const promises = {}

export function fontOf (key) {
  return SIGNATURE_FONTS.find((f) => f.key === key) || SIGNATURE_FONTS[0]
}

export function storedFontKey () {
  try {
    const key = window.localStorage.getItem(STORE_KEY)

    return SIGNATURE_FONTS.some((f) => f.key === key) ? key : SIGNATURE_FONTS[0].key
  } catch (e) {
    return SIGNATURE_FONTS[0].key
  }
}

export function saveFontKey (key) {
  try { window.localStorage.setItem(STORE_KEY, key) } catch (e) {}
  // Les aperçus posés dans les cadres du document (area.vue) suivent l'écriture choisie.
  window.dispatchEvent(new CustomEvent('lz-font-change', { detail: key }))
}

export function loadSignatureFont (key) {
  const font = fontOf(key)

  if (!promises[font.key]) {
    const base = '/lizont/fonts/' + font.key
    const faces = [new FontFace(font.family, `url(${base}.woff2) format("woff2")`, { unicodeRange: LATIN, display: 'block' })]

    if (font.ext) faces.push(new FontFace(font.family, `url(${base}-ext.woff2) format("woff2")`, { unicodeRange: LATIN_EXT, display: 'block' }))

    promises[font.key] = Promise.all(faces.map((face) => face.load().then((loaded) => document.fonts.add(loaded))))
      .catch((error) => { console.error('Écriture non chargée :', font.key, error) })
  }

  return promises[font.key]
}

export function loadAllSignatureFonts () {
  return Promise.all(SIGNATURE_FONTS.map((f) => loadSignatureFont(f.key)))
}

// #1316 : les autres écritures (environ 330 ko) ne servent qu'aux cartes de « Taper ». Elles partent après le
// chargement de la page, quand le navigateur est libre, pour ne pas retarder le document (mesuré : 1,3 s de plus en 4G
// quand la signature est la première étape). « Taper » touché avant : loadAllSignatureFonts() les demande tout de suite.
let idleQueued = null

export function loadAllSignatureFontsWhenIdle () {
  if (idleQueued) return idleQueued

  idleQueued = new Promise((resolve) => {
    const go = () => {
      const run = () => resolve(loadAllSignatureFonts())

      if (typeof window.requestIdleCallback === 'function') window.requestIdleCallback(run, { timeout: 2500 })
      else setTimeout(run, 600)
    }

    if (document.readyState === 'complete') go()
    else window.addEventListener('load', go, { once: true })
  })

  return idleQueued
}

// Écrit `text` au centre du canevas, posé sur la ligne de base du pavé (74 % de la hauteur, comme le trait gris de
// signature.css) et réduit jusqu'à tenir dans la largeur moins une marge. `scale` = la densité du canevas.
export function drawTypedText (canvas, text, key, scale, { baseline = 0.72, margin = 32, sizeFactor = 1 } = {}) {
  const font = fontOf(key)
  const context = canvas.getContext('2d')
  const width = canvas.width / scale
  const height = canvas.height / scale
  let size = Math.round(font.size * sizeFactor)

  const setSize = (s) => { context.font = `${s}px "${font.family}", cursive` }

  setSize(size)

  while (size > 8 && context.measureText(text).width > width - margin * 2) {
    size -= 1
    setSize(size)
  }

  context.clearRect(0, 0, width, height)
  context.fillStyle = inkColor()
  context.textAlign = 'center'
  context.textBaseline = 'alphabetic'
  context.fillText(text, width / 2, height * baseline)
}

// L'encre qui s'écrit : la classe lz-inking (signature.css, révélation de gauche à droite) posée le temps d'un tracé.
export function inkOnce (el, ms = 900) {
  if (!el) return
  if (window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches) return

  el.classList.remove('lz-inking')
  // Relire la mise en page relance l'animation même si la classe vient d'être retirée.
  void el.offsetWidth
  el.classList.add('lz-inking')
  clearTimeout(el.lzInkTimer)
  el.lzInkTimer = setTimeout(() => el.classList.remove('lz-inking'), ms)
}
