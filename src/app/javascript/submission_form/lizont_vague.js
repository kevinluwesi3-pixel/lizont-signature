// Lizont (#1312) : la signature par appui long, avec la vague de la librairie. Doigt (souris, Espace, Entrée) posé sur
// le bouton : la vague se rassemble sous lui (son anticipation, pilotée par `scrub` de 0 à son point de départ au fil
// du maintien ; un appui plus ferme rassemble plus profond) ; relâché trop tôt : elle se replie dans le bouton ; tenu
// jusqu'au bout : elle part aussitôt et emporte la page vers « C'est signé » (signWave). Repli : waveToEnd, la vague
// après l'encre dans les cadres, si elle n'a pas pu se préparer pendant le maintien.
// Le moteur de la vague est « Distortion waves » de Libraries.dev (Jakub Antalik, licence MIT), compilé tel quel dans
// public/lizont/vendor/distortion-waves.js (licence et révision à côté : distortion-waves.LICENSE.txt). Il n'est chargé
// qu'au moment de signer (préchargé quand la fenêtre de signature s'ouvre).
// Ce fichier n'en garde que le branchement : un calque fixe sur toute la fenêtre, une image de ce qui est à l'écran
// tirée des boîtes, des images et du texte de la page (les pages du PDF sont des images : la recopie complète du DOM du
// moteur, trop lourde sur un long document, n'est pas utilisée), puis la vague, puis la page suivante.
// Sans WebGL 2, avec le mouvement réduit, ou si quoi que ce soit échoue : rien, la page de fin arrive comme avant.

const MODULE = '/lizont/vendor/distortion-waves.js'

let loading = null

function load () {
  if (!loading) {
    loading = import(/* webpackIgnore: true */ new URL(MODULE, window.location.origin).href).catch((e) => {
      loading = null
      throw e
    })
  }

  return loading
}

function canWave () {
  if (window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches) return false

  try {
    return !!document.createElement('canvas').getContext('webgl2')
  } catch (e) {
    return false
  }
}

// À l'ouverture de la fenêtre de signature : le module arrive pendant qu'on signe.
export function prefetchWave () {
  if (canWave()) load().catch(() => {})
}

// La nuit suit l'appareil, comme la page (signature.tokens.css) : la vague se dessine pour un fond sombre.
function night () {
  return !!(window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches)
}

function token (name) {
  return getComputedStyle(document.documentElement).getPropertyValue(name).trim()
}

function visible (el, cs) {
  if (typeof el.checkVisibility === 'function') return el.checkVisibility({ opacityProperty: true, visibilityProperty: true })

  return cs.display !== 'none' && cs.visibility !== 'hidden' && parseFloat(cs.opacity) > 0.02
}

// Un texte réservé aux lecteurs d'écran (rogné à un pixel, « sr-only ») ne se peint pas.
function hiddenText (el, seen) {
  for (let e = el; e && e !== document.body; e = e.parentElement) {
    if (seen.has(e)) return seen.get(e)

    const cs = getComputedStyle(e)
    const tiny = e.offsetWidth <= 2 || e.offsetHeight <= 2
    const cut = (cs.clip && cs.clip !== 'auto') || (cs.clipPath && cs.clipPath !== 'none') || (cs.overflow !== 'visible' && tiny)

    if (cut) {
      seen.set(el, true)

      return true
    }
  }

  seen.set(el, false)

  return false
}

// Les mots d'un nœud de texte, à leur place (police, taille et couleur calculées).
function paintWords (x, node, cs, h, budget) {
  const range = document.createRange()
  const text = node.nodeValue
  const size = parseFloat(cs.fontSize) || 14
  const re = /\S+/g
  let m
  let n = 0

  x.font = `${cs.fontStyle} ${cs.fontWeight} ${size}px ${cs.fontFamily}`
  x.fillStyle = cs.color

  while ((m = re.exec(text)) && n < budget) {
    range.setStart(node, m.index)
    range.setEnd(node, m.index + m[0].length)

    const r = range.getClientRects()[0]

    if (!r || r.bottom < 0 || r.top > h) continue

    x.fillText(m[0], r.left, r.top + (r.height + size * 0.7) / 2)
    n++
  }

  return n
}

// L'image de l'écran : chaque boîte peinte (fond, bordure arrondie), chaque image ou canevas et chaque texte, là où
// ils sont dans la fenêtre, rangés comme le navigateur les empile (les couches au z-index le plus haut, la fenêtre de
// signature et son voile, par-dessus le document). Ni ombres ni dégradés : la vague les plie, l'écart ne se voit pas.
// root : l'arbre à peindre (la page, ou la scène de fin glissée dans le calque de la vague) ; free : ignorer
// l'opacité (le calque de la scène de fin est transparent tant que la vague ne l'a pas révélé).
function paintScreen (req, skip, root = document.body, free = false) {
  const w = req.width
  const h = req.height
  const c = document.createElement('canvas')

  c.width = Math.max(1, Math.round(w * req.scale))
  c.height = Math.max(1, Math.round(h * req.scale))

  const x = c.getContext('2d')

  x.scale(req.scale, req.scale)
  x.fillStyle = getComputedStyle(document.body).backgroundColor || req.background
  x.fillRect(0, 0, w, h)
  x.textBaseline = 'alphabetic'

  const layers = new Map([[root, 0]])
  const seen = new Map()
  const ops = []
  const all = root.getElementsByTagName('*')
  const seenOk = free ? (el) => el.checkVisibility ? el.checkVisibility({ visibilityProperty: true }) : true : null

  for (let i = 0; i < all.length; i++) {
    const el = all[i]
    const parent = layers.get(el.parentElement) ?? 0

    if (skip(el) || ['SCRIPT', 'STYLE', 'TEMPLATE', 'NOSCRIPT'].includes(el.tagName)) {
      layers.set(el, parent)
      continue
    }

    const cs = getComputedStyle(el)
    const z = cs.position !== 'static' && cs.zIndex !== 'auto' ? parseInt(cs.zIndex, 10) || 0 : null
    const layer = z === null ? parent : parent + (parent === 0 ? z : z / 1000)

    layers.set(el, layer)

    const r = el.getBoundingClientRect()

    if (r.width < 1 || r.height < 1 || r.bottom < 0 || r.right < 0 || r.top > h || r.left > w || !(free ? seenOk(el) : visible(el, cs))) continue

    ops.push({ layer, i: ops.length, el, cs, r })

    for (let t = el.firstChild; t; t = t.nextSibling) {
      if (t.nodeType === 3 && t.nodeValue.trim()) ops.push({ layer, i: ops.length, text: t, cs, el })
    }
  }

  ops.sort((a, b) => a.layer - b.layer || a.i - b.i)

  let words = 0

  for (const op of ops) {
    const { el, cs, r } = op

    if (op.text) {
      if (words < 4000 && !hiddenText(el, seen)) words += paintWords(x, op.text, cs, h, 4000 - words)
      continue
    }

    try {
      if ((el.tagName === 'IMG' && el.complete && el.naturalWidth) || (el.tagName === 'CANVAS' && el.width)) {
        // Le filtre d'écran (l'encre du pavé éclaircie la nuit) passe aussi dans l'image.
        if (cs.filter && cs.filter !== 'none') x.filter = cs.filter
        x.drawImage(el, r.left, r.top, r.width, r.height)
        x.filter = 'none'
        continue
      }
    } catch (e) {}

    const radius = Math.min(parseFloat(cs.borderTopLeftRadius) || 0, r.height / 2)
    const bg = cs.backgroundColor

    // Un fond en dégradé (le bouton violet) : ses couleurs de début et de fin, de haut en bas.
    const stops = (cs.backgroundImage || '').includes('gradient') ? cs.backgroundImage.match(/rgba?\([^)]*\)/g) : null
    let fill = bg && bg !== 'transparent' && !/rgba\([^)]*,\s*0\)$/.test(bg) ? bg : null

    if (stops && stops.length > 1) {
      fill = x.createLinearGradient(0, r.top, 0, r.bottom)
      fill.addColorStop(0, stops[0])
      fill.addColorStop(1, stops[stops.length - 1])
    }

    if (fill) {
      // L'ombre portée (la première, hors ombres intérieures) : la fenêtre de signature garde son relief.
      const sh = cs.boxShadow && cs.boxShadow !== 'none' ? cs.boxShadow.split(/,(?![^(]*\))/).find((v) => !v.includes('inset')) : null
      const m = sh && sh.match(/(rgba?\([^)]*\))\s+(-?[\d.]+)px\s+(-?[\d.]+)px\s+([\d.]+)px/)

      if (m) {
        x.shadowColor = m[1]
        x.shadowOffsetX = +m[2] * req.scale
        x.shadowOffsetY = +m[3] * req.scale
        x.shadowBlur = +m[4] * req.scale
      }

      x.fillStyle = fill
      x.beginPath()
      if (x.roundRect) x.roundRect(r.left, r.top, r.width, r.height, radius)
      else x.rect(r.left, r.top, r.width, r.height)
      x.fill()
      x.shadowColor = 'transparent'
      x.shadowBlur = x.shadowOffsetX = x.shadowOffsetY = 0
    }

    const bw = parseFloat(cs.borderTopWidth) || 0

    if (bw > 0 && cs.borderTopStyle !== 'none' && bw === (parseFloat(cs.borderBottomWidth) || 0)) {
      x.strokeStyle = cs.borderTopColor
      x.lineWidth = bw
      x.beginPath()
      if (x.roundRect) x.roundRect(r.left + bw / 2, r.top + bw / 2, r.width - bw, r.height - bw, radius)
      else x.rect(r.left + bw / 2, r.top + bw / 2, r.width - bw, r.height - bw)
      x.stroke()
    }
  }

  // Une image d'une autre origine rendrait l'image illisible par WebGL : alors la vague sans loupe (couleur seule).
  x.getImageData(0, 0, 1, 1)

  return c
}

function paintEnd (req) {
  const c = document.createElement('canvas')

  c.width = Math.max(1, Math.round(req.width * req.scale))
  c.height = Math.max(1, Math.round(req.height * req.scale))

  const x = c.getContext('2d')

  // La même scène que .lz-wave-end : le bandeau clair, puis le fond profond.
  const split = (parseFloat(token('--lz-wave-split')) || 58) / 100

  x.fillStyle = token('--lz-stage-top') || req.background
  x.fillRect(0, 0, c.width, c.height)
  x.fillStyle = token('--lz-stage-deep') || req.background
  x.fillRect(0, Math.round(c.height * split), c.width, c.height)

  return c
}

// from : la place du bouton qui a signé ({ x, y, w, h } dans la fenêtre) ; onCovered : appelé dès que la scène de fin
// couvre l'écran (la page suivante se charge pendant que la lueur des bords s'éteint). Rend true si la vague a couru.
export async function waveToEnd ({ from, onCovered } = {}) {
  if (!canWave()) return false

  const t0 = performance.now()
  let mod

  try {
    mod = await Promise.race([load(), new Promise((resolve, reject) => setTimeout(() => reject(new Error('lent')), 1500))])
  } catch (e) {
    return false
  }

  const root = document.createElement('div')
  const content = document.createElement('div')
  const end = document.createElement('div')

  root.className = 'lz-wave'
  root.setAttribute('aria-hidden', 'true')
  content.className = 'lz-wave-layer'
  end.className = 'lz-wave-layer lz-wave-end'
  root.append(content, end)
  document.body.appendChild(root)

  const stats = { capture: 0 }
  const skip = (el) => el === root || root.contains(el)
  let wave = null

  try {
    await new Promise((resolve, reject) => {
      const guard = setTimeout(() => reject(new Error('trop long')), 4500)

      wave = new mod.WaveController(root, content, end)
      wave.update({
        type: 'vertical',
        palette: token('--lz-brand'),
        appearance: night() ? 'dark' : 'light',
        live: false,
        prewarm: false,
        capture: (req) => {
          const t = performance.now()
          const pic = req.slot === 'revealed' ? paintEnd(req) : paintScreen(req, skip)

          stats.capture += performance.now() - t

          return pic
        },
        onFinish: () => {
          clearTimeout(guard)
          resolve()
        }
      })

      wave.prepare().then(() => {
        stats.ready = performance.now() - t0
        window.__lzWave = { ok: 'en route', ...stats }
        wave.play({ source: from && from.w ? from : undefined })

        const watch = () => {
          if (!wave || !root.isConnected) return
          if (wave.debug.progress >= 0.7) {
            stats.covered = performance.now() - t0
            onCovered?.()
          } else {
            requestAnimationFrame(watch)
          }
        }

        requestAnimationFrame(watch)
      }, reject)
    })
  } catch (e) {
    wave?.destroy()
    root.remove()
    window.__lzWave = { ok: false, error: String(e), ...stats }

    return false
  }

  stats.total = performance.now() - t0
  window.__lzWave = { ok: true, ...stats }

  // Le calque reste (couleur de la page de fin) jusqu'à ce que la page suivante le remplace : pas d'éclair.
  return true
}

// La vague du maintien. arm(bouton) quand la fenêtre de signature s'ouvre ; hold(avancée 0 à 1, fermeté 0 à 1) à chaque
// image du maintien ; release() si l'on lâche trop tôt ; launch() au bout (rend { covered } : la scène de fin couvre
// l'écran) ; abort() si l'envoi échoue (la vague se replie) ; disarm() quand la fenêtre se ferme.
export function signWave () {
  let mod = null
  let wave = null
  let root = null
  let content = null
  let base = null
  let launchAt = 0
  let firmUsed = -1
  let style = null
  let version = 0
  let launched = null
  let end = null
  let timer = 0

  const skip = (el) => !!root && (el === root || root.contains(el))
  const rectOf = (el) => {
    const r = el.getBoundingClientRect()

    return { x: r.left, y: r.top, w: r.width, h: r.height }
  }

  function build (button) {
    root = document.createElement('div')
    content = document.createElement('div')

    end = document.createElement('div')

    root.className = 'lz-wave'
    root.setAttribute('aria-hidden', 'true')
    content.className = 'lz-wave-layer'
    end.className = 'lz-wave-layer lz-wave-end'
    root.append(content, end)
    document.body.appendChild(root)

    base = {
      type: 'vertical',
      palette: token('--lz-brand'),
      appearance: night() ? 'dark' : 'light',
      live: true,
      prewarm: false,
      source: rectOf(button),
      // La scène de fin : la vraie page « C'est signé » dès qu'elle est glissée dans le calque, sinon ses couleurs.
      capture: (req) => req.slot === 'revealed'
        ? (end.firstElementChild ? paintScreen(req, () => false, end, true) : paintEnd(req))
        : paintScreen(req, skip)
    }
    wave = new mod.WaveController(root, content, end)
    wave.update(base)
    wave.prepare().catch(() => {})
  }

  const api = {
    get armed () { return !!wave },
    arm (button) {
      if (!button || wave || !canWave()) return

      if (mod) build(button)
      else load().then((m) => { mod = m; if (!wave && button.isConnected) build(button) }).catch(() => {})
    },
    hold (progress, firm, button) {
      if (!wave || launched) return

      if (firmUsed < 0 || firm > firmUsed + 0.1) {
        // Un appui plus ferme rassemble plus profond (attraction, aspiration, lueur et points de l'anticipation).
        const k = 0.7 + 0.6 * Math.max(0, Math.min(1, firm))
        const d = mod.defaultStyle('vertical')

        // L'attraction et l'aspiration restent douces (la fenêtre bouge à peine, rien ne saute au départ du maintien,
        // la décharge du pavé reste à sa place) ; la lueur et les points du rassemblement gardent leur force.
        firmUsed = firm
        style = { pull: d.pull * 0.35 * k, inhale: d.inhale * 0.35 * k, gatherGlow: d.gatherGlow * k, gatherDots: Math.min(1.5, d.gatherDots * k) }
        launchAt = d.anticipation / mod.duration(d)
      }

      // L'image de l'écran est refaite au premier instant de chaque appui (la signature a pu changer).
      if (progress === 0) content.setAttribute('data-lz-v', String(++version))
      if (button) base.source = rectOf(button)
      wave.update({ ...base, waveStyle: style, scrub: Math.max(0.0001, progress) * launchAt })
    },
    release () {
      if (!wave || launched) return

      firmUsed = -1
      wave.update({ ...base, waveStyle: style, scrub: null })
    },
    // Au bout du maintien : la décharge du pavé joue d'abord, la vague part `delay` ms plus tard, pendant qu'elle
    // s'éteint. Rend tout de suite { covered } (la scène de fin couvre l'écran).
    launch (delay = 0) {
      if (!wave || launched) return null

      let covered
      const promise = new Promise((resolve) => { covered = resolve })

      launched = { covered: promise }
      timer = setTimeout(() => {
        timer = 0
        if (!wave) return covered()

        const t0 = performance.now()

        wave.update({ ...base, waveStyle: style, scrub: null, revealed: true })

        const watch = () => {
          if (!wave) return covered()
          if (wave.debug.progress >= 0.7) {
            window.__lzWave = { ok: true, covered: performance.now() - t0 }
            covered()
          } else {
            requestAnimationFrame(watch)
          }
        }

        requestAnimationFrame(watch)
      }, delay)
      // Filet : la page suivante vient quoi qu'il arrive.
      setTimeout(covered, delay + 4000)

      return launched
    },
    // La vraie scène « C'est signé » (copie de la page de fin, déjà rendue par le serveur) glissée dans le calque : la
    // vague la révèle, puis la page de fin prend sa place sans rien changer à l'œil.
    showEnd (node) {
      if (!end || !node) return

      end.replaceChildren(node)
    },
    abort () {
      if (!wave) return

      if (timer) {
        clearTimeout(timer)
        timer = 0
        launched = null
        wave.update({ ...base, waveStyle: style, scrub: null })

        return
      }

      wave.reverse()

      const w = wave

      setTimeout(() => { if (wave === w) api.disarm() }, 1500)
    },
    disarm () {
      wave?.destroy()
      root?.remove()
      wave = root = content = null
      launched = null
      firmUsed = -1
    }
  }

  return api
}
