// Lizont (#1312, #1316) : le pavé de signature comme une petite scène de trackpad. Trois moments :
//   1. pendant l'écriture : le trait frais sort CHAUD, de la couleur de la charge et un peu plus large que l'encre, sur
//      un calque posé par-dessus, puis il refroidit en encre en moins d'une demi-seconde ; écrit vite, de rares
//      étincelles partent de la pointe ;
//   2. au lâcher du doigt, une fois la signature assez longue (minLength, en px de tracé) et après un court repos : la
//      charge court dans la rainure de la ligne, de gauche à droite (classe is-charging sur le pavé), le pavé s'allume,
//      quelques étincelles sortent au bout de la rainure, puis la rainure reste teintée et « Signature prise » s'écrit
//      dessous (classe is-taken) ; un nouveau trait, « Effacer » ou un changement de mode la vident ;
//   3. à la validation, discharge() : une décharge dans le pavé, sur un calque FIXE posé dans le document (il survit à
//      la fermeture de la fenêtre) : le contour s'allume d'un coup, deux courants en font le tour, quelques éclairs fins
//      le traversent, des étincelles jaillissent, retombent, rebondissent sur les bords et s'éteignent. Moins d'une
//      seconde ; le calque est retiré à coup sûr (fin de course, ou minuterie de secours).
// Le canevas de la signature n'est jamais dessiné : on le lit seulement (la sortie de « Effacer »). L'image envoyée
// garde donc l'encre --lz-pen. Les couleurs viennent des jetons --lz-fx-* (public/lizont/signature.tokens.css), lus au
// début de chaque geste (la nuit suit l'appareil). Sans contexte 2D (mémoire de WebKit), sans requestAnimationFrame ou
// avec le mouvement réduit : rien ne se dessine, rien ne sonne, aucune erreur ne remonte, la signature part quand même.

import { touch as soundTouch, chime as soundChime, grain as soundGrain } from './lizont_son'

const MAX_DPR = 2
const HOT_LIFE = 460
const HOT_HALO = 0.3
const HOT_STEPS = 10
const SPARK_SPEED = 2.1
const SPARK_GAP = 70
const MAX_WRITE_SPARKS = 10
const REST_DELAY = 480
const COURSE_TIME = 820
const END_SPARKS = 6
const BURST_END = 900
const BURST_GUARD = 1400
const BURST_MARGIN = 28
const GRAVITY = 0.0019
const GHOST_LIFE = 280

const TOKENS = {
  mix: '--lz-fx-mix',
  glow: '--lz-fx-glow',
  hot: '--lz-fx-hot',
  hotHalo: '--lz-fx-hot-halo',
  courseTime: '--lz-fx-course-time',
  glowSoft: '--lz-fx-glow-soft',
  ember: '--lz-fx-ember',
  emberHot: '--lz-fx-ember-hot',
  arc: '--lz-fx-arc',
  arcCore: '--lz-fx-arc-core',
  arcHalo: '--lz-fx-arc-halo',
  rim: '--lz-fx-rim',
  rimHalo: '--lz-fx-rim-halo',
  wash: '--lz-fx-wash'
}

function motionQuery () {
  try {
    return window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : null
  } catch (e) {
    return null
  }
}

const quiet = motionQuery()

function reduced () {
  return !!(quiet && quiet.matches)
}

function clock () {
  return (window.performance && performance.now()) || Date.now()
}

function frame (fn) {
  return typeof window.requestAnimationFrame === 'function' ? window.requestAnimationFrame(fn) : 0
}

function unframe (id) {
  if (id && typeof window.cancelAnimationFrame === 'function') window.cancelAnimationFrame(id)
}

function dpr () {
  return Math.min(MAX_DPR, Math.max(1, window.devicePixelRatio || 1))
}

function palette () {
  const style = getComputedStyle(document.documentElement)
  const p = {}

  Object.keys(TOKENS).forEach((key) => { p[key] = style.getPropertyValue(TOKENS[key]).trim() })
  if (p.mix !== 'lighter') p.mix = 'source-over'
  if (!p.hot) p.hot = p.glow
  if (!p.hotHalo) p.hotHalo = p.glowSoft
  p.course = parseFloat(p.courseTime) || COURSE_TIME

  return p
}

function context (cnv) {
  try {
    return cnv.getContext('2d') || null
  } catch (e) {
    return null
  }
}

// Un petit générateur pseudo-aléatoire à graine (congruence linéaire) : un éclair garde sa forme d'une image à l'autre.
function seeded (seed) {
  let s = (seed * 2654435761) >>> 0

  return () => {
    s = (Math.imul(s, 1664525) + 1013904223) >>> 0

    return s / 4294967296
  }
}

function clamp (v, a, b) {
  return v < a ? a : v > b ? b : v
}

// Le contour arrondi d'un rectangle comme une suite de segments (droites et quarts de cercle), parcouru dans le sens des
// aiguilles d'une montre à partir du milieu du bas. at(s) rend le point à la distance s (modulo le périmètre).
function outline (x, y, w, h, r) {
  r = Math.max(0, Math.min(r, w / 2, h / 2))

  const q = (Math.PI / 2) * r
  const parts = [
    { len: w / 2 - r, at: (u) => [x + w / 2 - u, y + h] },
    { len: q, at: (u) => { const a = Math.PI / 2 + u / r; return [x + r + Math.cos(a) * r, y + h - r + Math.sin(a) * r] } },
    { len: h - 2 * r, at: (u) => [x, y + h - r - u] },
    { len: q, at: (u) => { const a = Math.PI + u / r; return [x + r + Math.cos(a) * r, y + r + Math.sin(a) * r] } },
    { len: w - 2 * r, at: (u) => [x + r + u, y] },
    { len: q, at: (u) => { const a = -Math.PI / 2 + u / r; return [x + w - r + Math.cos(a) * r, y + r + Math.sin(a) * r] } },
    { len: h - 2 * r, at: (u) => [x + w, y + r + u] },
    { len: q, at: (u) => { const a = u / r; return [x + w - r + Math.cos(a) * r, y + h - r + Math.sin(a) * r] } },
    { len: w / 2 - r, at: (u) => [x + w - r - u, y + h] }
  ].filter((p) => p.len > 0)
  const length = parts.reduce((sum, p) => sum + p.len, 0)

  return {
    length,
    at (s) {
      let u = ((s % length) + length) % length

      for (const p of parts) {
        if (u <= p.len) return p.at(u)
        u -= p.len
      }

      return parts[parts.length - 1].at(parts[parts.length - 1].len)
    }
  }
}

function roundedPath (g, x, y, w, h, r) {
  r = Math.max(0, Math.min(r, w / 2, h / 2))
  g.beginPath()
  g.moveTo(x + r, y)
  g.arcTo(x + w, y, x + w, y + h, r)
  g.arcTo(x + w, y + h, x, y + h, r)
  g.arcTo(x, y + h, x, y, r)
  g.arcTo(x, y, x + w, y, r)
  g.closePath()
}

// Un éclair : une marche guidée de A vers B. À chaque pas, le cap vise B, plus une déviation qui garde un peu de la
// précédente (le tracé s'engage dans un sens puis repart en zigzag) et qui se resserre à l'approche de B.
function walk (ax, ay, bx, by, rnd, stepHint) {
  const total = Math.hypot(bx - ax, by - ay)
  const step = clamp(stepHint || total / 13, 5, 20)
  const pts = [[ax, ay]]
  let x = ax
  let y = ay
  let swerve = 0

  for (let i = 0; i < 90; i++) {
    const left = Math.hypot(bx - x, by - y)

    if (left <= step * 0.8) break

    const closing = 1 - left / total

    swerve = swerve * 0.4 + (rnd() - 0.5) * 2.3

    const heading = Math.atan2(by - y, bx - x) + swerve * (1 - 0.8 * closing)
    const len = step * (0.5 + rnd() * 0.9)

    x += Math.cos(heading) * len
    y += Math.sin(heading) * len
    pts.push([x, y])
  }

  pts.push([bx, by])

  return pts
}

// Un éclair complet : le tronc, et quelques rameaux qui partent de côté et meurent vite.
function bolt (a, b, seed) {
  const rnd = seeded(seed)
  const trunk = walk(a[0], a[1], b[0], b[1], rnd)
  const twigs = []
  const total = Math.hypot(b[0] - a[0], b[1] - a[1])

  for (let i = 2; i < trunk.length - 2 && twigs.length < 3; i++) {
    if (rnd() > 0.2) continue

    const [px, py] = trunk[i]
    const [qx, qy] = trunk[i + 1]
    const side = rnd() < 0.5 ? -1 : 1
    const dir = Math.atan2(qy - py, qx - px) + side * (0.45 + rnd() * 0.6)
    const len = total * (0.12 + rnd() * 0.2)

    twigs.push(walk(px, py, px + Math.cos(dir) * len, py + Math.sin(dir) * len, rnd, 6))
  }

  return { trunk, twigs }
}

function strokePath (g, pts) {
  g.beginPath()
  g.moveTo(pts[0][0], pts[0][1])
  for (let i = 1; i < pts.length; i++) g.lineTo(pts[i][0], pts[i][1])
  g.stroke()
}

// Une étincelle : un trait court dans le sens de sa vitesse, chaud au début, braise ensuite, avec un halo rond.
function drawSpark (g, s, col, hot) {
  const life = s.age / s.life
  const fade = life < 0.45 ? 1 : Math.pow(1 - (life - 0.45) / 0.55, 1.2)

  if (fade <= 0) return

  const speed = Math.hypot(s.vx, s.vy)
  const tail = Math.max(1.6, speed * 20)
  const ux = speed > 0 ? s.vx / speed : 0
  const uy = speed > 0 ? s.vy / speed : 1

  g.globalAlpha = fade * 0.22
  g.fillStyle = col
  g.beginPath()
  g.arc(s.x, s.y, s.size * 1.9, 0, Math.PI * 2)
  g.fill()

  g.globalAlpha = fade
  g.strokeStyle = life < 0.3 ? hot : col
  g.lineWidth = s.size
  g.lineCap = 'round'
  g.beginPath()
  g.moveTo(s.x, s.y)
  g.lineTo(s.x - ux * tail, s.y - uy * tail)
  g.stroke()
}

// La décharge : son propre calque fixe, sa propre boucle, indépendante du pavé. `rect` : la place du pavé dans la
// fenêtre ; `radius` : son arrondi ; `strength` : 0 à 1.
function burst (rect, radius, strength) {
  if (reduced() || !rect.width || !rect.height || typeof window.requestAnimationFrame !== 'function') return

  const layer = document.createElement('canvas')

  layer.className = 'lz-fx-burst'

  const g = context(layer)

  if (!g) return

  const col = palette()
  const ratio = dpr()
  const M = BURST_MARGIN
  const W = rect.width
  const H = rect.height
  const s = clamp(strength, 0, 1)
  const box = outline(M, M, W, H, radius)
  const rnd = seeded(Math.floor(clock()) ^ 6247257)

  layer.setAttribute('aria-hidden', 'true')
  layer.width = Math.round((W + 2 * M) * ratio)
  layer.height = Math.round((H + 2 * M) * ratio)
  layer.style.left = (rect.left - M) + 'px'
  layer.style.top = (rect.top - M) + 'px'
  layer.style.width = (W + 2 * M) + 'px'
  layer.style.height = (H + 2 * M) + 'px'

  // Les éclairs : chacun relie deux points du contour éloignés d'un tiers à deux tiers du tour, à des instants décalés.
  const bolts = []
  const count = 2 + Math.round(2 * s)

  for (let i = 0; i < count; i++) {
    const from = rnd() * box.length
    const to = from + box.length * (0.32 + rnd() * 0.36)
    const start = 10 + i * (55 + rnd() * 45)

    bolts.push({ a: box.at(from), b: box.at(to), start, life: 110 + rnd() * 60, seed: Math.floor(rnd() * 1e9), shape: null, reshaped: false })
  }

  // Les étincelles : nées aux deux bouts de chaque éclair et le long du tronc, au moment où il frappe.
  const sparks = []
  const perBolt = Math.round((14 + 22 * s) / count)

  bolts.forEach((b) => {
    b.shape = bolt(b.a, b.b, b.seed)

    for (let k = 0; k < perBolt; k++) {
      const pts = b.shape.trunk
      const where = k < 2 ? (k === 0 ? pts[0] : pts[pts.length - 1]) : pts[Math.floor(rnd() * pts.length)]

      sparks.push({
        x: clamp(where[0], M + 2, M + W - 2),
        y: clamp(where[1], M + 2, M + H - 2),
        vx: (rnd() - 0.5) * 1.1,
        vy: -(0.28 + rnd() * 0.7),
        size: 0.9 + rnd() * 1.2,
        age: 0,
        life: 520 + rnd() * 300,
        born: b.start + rnd() * 40,
        alive: false
      })
    }
  })

  const t0 = clock()
  let last = t0
  let raf = 0
  let gone = false

  const remove = () => {
    if (gone) return
    gone = true
    unframe(raf)
    clearTimeout(guard)
    if (layer.parentNode) layer.parentNode.removeChild(layer)
  }

  const guard = setTimeout(remove, BURST_GUARD)

  const step = (nowT) => {
    raf = 0

    if (gone) return

    try {
      const t = (nowT || clock()) - t0

      if (t >= BURST_END || reduced()) return remove()

      const dt = Math.max(0, Math.min(50, (nowT || clock()) - last))

      last = nowT || clock()

      g.setTransform(ratio, 0, 0, ratio, 0, 0)
      g.clearRect(0, 0, W + 2 * M, H + 2 * M)
      g.globalCompositeOperation = col.mix
      g.lineJoin = 'round'
      g.lineCap = 'round'

      // L'éclat du contour : il monte en 45 ms, puis s'éteint en courbe exponentielle.
      const lit = t < 45 ? t / 45 : Math.exp(-(t - 45) / 210)
      const peak = (0.65 + 0.35 * s) * lit

      // Dans le pavé : la lueur d'ensemble, les éclairs et les étincelles, coupés à l'arrondi.
      g.save()
      roundedPath(g, M, M, W, H, radius)
      g.clip()

      if (t < 280) {
        g.globalAlpha = (t < 40 ? t / 40 : 1 - (t - 40) / 240) * (0.7 + 0.3 * s)
        g.fillStyle = col.wash
        g.fillRect(M, M, W, H)
      }

      bolts.forEach((b) => {
        const age = t - b.start

        if (age < 0 || age > b.life) return

        // À mi-vie l'éclair change de forme une fois (le scintillement d'un arc), mêmes bouts.
        if (!b.reshaped && age > b.life * 0.45) {
          b.reshaped = true
          b.shape = bolt(b.a, b.b, (b.seed * 31 + 17) >>> 0)
        }

        const k = age / b.life
        const flick = 0.75 + 0.25 * Math.sin(age * 0.11 + b.seed)
        const alpha = (k < 0.12 ? k / 0.12 : Math.pow(1 - (k - 0.12) / 0.88, 1.6)) * flick

        const layers = [[col.arcHalo, 6.5, 0.9], [col.arc, 2, 1], [col.arcCore, 0.8, 1]]

        layers.forEach(([color, width, a]) => {
          g.strokeStyle = color
          g.lineWidth = width
          g.globalAlpha = alpha * a
          strokePath(g, b.shape.trunk)
          g.lineWidth = width * 0.55
          g.globalAlpha = alpha * a * 0.7
          b.shape.twigs.forEach((tw) => strokePath(g, tw))
        })
      })

      // Les étincelles : pesanteur, un peu de frottement de l'air, rebonds amortis sur les quatre bords du pavé.
      for (const p of sparks) {
        if (t < p.born) continue
        p.alive = true

        let left = dt

        while (left > 0) {
          const h = Math.min(8, left)

          left -= h
          p.vy += GRAVITY * h
          p.vx *= Math.exp(-0.0011 * h)
          p.x += p.vx * h
          p.y += p.vy * h

          const floor = M + H - 2

          if (p.y > floor) {
            const hit = p.vy

            p.y = floor - (p.y - floor)
            p.vy = -p.vy * 0.42
            p.vx *= 0.8

            if (hit > 0.2 && p.age < p.life * 0.85) soundGrain(clamp(hit / 0.6, 0, 1), ((p.x - M) / W) * 2 - 1)
          }

          if (p.y < M + 2) { p.y = M + 2; p.vy = Math.abs(p.vy) * 0.5 }
          if (p.x < M + 2) { p.x = M + 2; p.vx = Math.abs(p.vx) * 0.55 }
          if (p.x > M + W - 2) { p.x = M + W - 2; p.vx = -Math.abs(p.vx) * 0.55 }
        }

        p.age += dt
        if (p.age < p.life) drawSpark(g, p, col.ember, col.emberHot)
      }

      g.restore()

      // Le contour : un halo large, un trait, puis deux courants qui partent du bas et se rejoignent en haut.
      if (peak > 0.01) {
        roundedPath(g, M, M, W, H, radius)
        g.strokeStyle = col.rimHalo
        g.lineWidth = 9
        g.globalAlpha = peak * 0.8
        g.stroke()
        g.strokeStyle = col.rim
        g.lineWidth = 1.6
        g.globalAlpha = peak
        g.stroke()
      }

      const run = t / 340

      if (run < 1.15) {
        const head = Math.min(1, run) * box.length / 2
        const fadeRun = run < 1 ? 1 : 1 - (run - 1) / 0.15

        ;[1, -1].forEach((dir) => {
          for (let i = 0; i < 10; i++) {
            const back = i * 5
            const [x, y] = box.at(dir * Math.max(0, head - back))

            g.globalAlpha = fadeRun * (1 - i / 10) * 0.9
            g.fillStyle = i < 2 ? col.arcCore : col.arc
            g.beginPath()
            g.arc(x, y, i < 2 ? 2 : 1.6 * (1 - i / 14), 0, Math.PI * 2)
            g.fill()
          }
        })
      }

      g.globalAlpha = 1
      raf = frame(step)
    } catch (e) {
      remove()
    }
  }

  document.body.appendChild(layer)
  raf = frame(step)
}

// Rappels (facultatifs) : onTaken quand la rainure est prise (course finie, ou tout de suite sans animation), onShort au
// repos d'une signature trop courte pour la course, onCleared quand « Effacer » vide le pavé.
export function attachCharge ({ pad, canvas, heat, padEl, charge, minLength = 180, onTaken, onShort, onCleared } = {}) {
  const g = heat ? context(heat) : null
  const handlers = []
  let col = null
  let trail = []
  let sparks = []
  let ghost = null
  let raf = 0
  let drawing = null
  let lastSpark = 0
  let restTimer = 0
  let courseTimers = []
  let lit = false
  const inkWidth = clamp(Number(pad && pad.maxWidth) || 2.6, 1, 6)
  const tell = (fn) => { try { if (typeof fn === 'function') fn() } catch (e) {} }
  let size = { w: 0, h: 0, ratio: 1 }
  let dead = false

  const on = (target, type, fn, opts) => {
    if (!target || !target.addEventListener) return
    target.addEventListener(type, fn, opts)
    handlers.push(() => target.removeEventListener(type, fn, opts))
  }

  // Le calque à la taille du pavé, densité plafonnée à 2 ; rien si le calque est caché (mode tapé, image envoyée).
  function fit () {
    if (!g || !heat) return false

    const w = heat.clientWidth
    const h = heat.clientHeight

    if (!w || !h) return false

    const ratio = dpr()

    if (w !== size.w || h !== size.h || ratio !== size.ratio) {
      heat.width = Math.round(w * ratio)
      heat.height = Math.round(h * ratio)
      size = { w, h, ratio }
    }

    return true
  }

  function wipe () {
    if (g && heat) {
      g.setTransform(1, 0, 0, 1, 0, 0)
      g.clearRect(0, 0, heat.width, heat.height)
    }
  }

  function stopLoop () {
    unframe(raf)
    raf = 0
  }

  function startLoop () {
    if (!raf && !dead && g) raf = frame(tick)
  }

  function tick (nowT) {
    raf = 0

    if (dead) return

    try {
      if (reduced()) {
        trail = []
        sparks = []
        ghost = null
        wipe()

        return
      }

      const t = nowT || clock()

      wipe()
      g.setTransform(size.ratio, 0, 0, size.ratio, 0, 0)
      g.globalCompositeOperation = col.mix
      g.lineCap = 'round'
      g.lineJoin = 'round'

      // La sortie de « Effacer » : l'empreinte de la signature, teintée, qui monte un peu et s'efface.
      if (ghost) {
        const k = (t - ghost.t) / GHOST_LIFE

        if (k >= 1) {
          ghost = null
        } else {
          const e = 1 - Math.pow(1 - k, 3)

          g.globalAlpha = (1 - k) * 0.9
          g.drawImage(ghost.image, ghost.x, ghost.y - 7 * e, ghost.w, ghost.h)
        }
      }

      // Le trait frais, chaud : la couleur de la charge par-dessus l'encre, un peu plus large qu'elle, qui refroidit
      // (opacité 1 - âge², donc franche puis vite éteinte) ; un halo doux sur la toute fin du trait seulement. Les
      // segments sont regroupés par paliers d'opacité en un seul chemin chacun : pas de perles aux jointures.
      trail = trail.filter((seg) => t - seg.t < HOT_LIFE)
      g.globalCompositeOperation = col.mix
      g.strokeStyle = col.hotHalo
      trail.forEach((seg) => {
        const k = (t - seg.t) / HOT_LIFE

        if (k >= HOT_HALO) return

        g.lineWidth = seg.w * 3.4
        g.globalAlpha = Math.pow(1 - k / HOT_HALO, 1.3)
        g.beginPath()
        g.moveTo(seg.x0, seg.y0)
        g.lineTo(seg.x1, seg.y1)
        g.stroke()
      })
      g.globalCompositeOperation = 'source-over'
      g.strokeStyle = col.hot
      g.lineWidth = inkWidth + 0.9

      let step = -1
      let open = false

      trail.forEach((seg) => {
        const k = (t - seg.t) / HOT_LIFE
        const level = Math.min(HOT_STEPS - 1, Math.floor(k * HOT_STEPS))

        if (level !== step) {
          if (open) g.stroke()
          step = level
          open = true
          g.globalAlpha = 1 - Math.pow((level + 0.5) / HOT_STEPS, 2)
          g.beginPath()
          g.moveTo(seg.x0, seg.y0)
        }

        g.lineTo(seg.x1, seg.y1)
      })
      if (open) g.stroke()
      g.globalCompositeOperation = col.mix

      // Les étincelles de l'écriture : quelques-unes, vite éteintes, sans son.
      const dt = 16

      sparks = sparks.filter((p) => p.age < p.life)
      sparks.forEach((p) => {
        p.vy += GRAVITY * 0.7 * dt
        p.x += p.vx * dt
        p.y += p.vy * dt
        p.age += dt
        drawSpark(g, p, col.ember, col.emberHot)
      })

      g.globalAlpha = 1

      if (trail.length || sparks.length || ghost) startLoop()
      else wipe()
    } catch (e) {
      trail = []
      sparks = []
      ghost = null
    }
  }

  function localPoint (e) {
    const r = drawing.rect

    return [e.clientX - r.left, e.clientY - r.top]
  }

  function onDown (e) {
    try {
      if (dead || drawing || (e.pointerType === 'mouse' && e.button !== 0)) return

      clearTimeout(restTimer)
      lit = false
      stopCourse()
      if (padEl) padEl.classList.add('is-inking')

      // Sans calque (mouvement réduit, pas de contexte 2D, pavé caché) : le geste est suivi sans rien peindre, pour que
      // la rainure dise quand même « prise » au lâcher.
      if (reduced() || !fit()) {
        drawing = { id: e.pointerId, quiet: true }

        return
      }

      col = palette()
      soundTouch()

      const rect = heat.getBoundingClientRect()

      drawing = { id: e.pointerId, rect, x: 0, y: 0, t: clock() }
      ;[drawing.x, drawing.y] = localPoint(e)
    } catch (err) {
      drawing = null
    }
  }

  function onMove (e) {
    if (!drawing || e.pointerId !== drawing.id || drawing.quiet) return

    try {
      if (reduced()) {
        drawing.quiet = true

        return
      }

      const list = typeof e.getCoalescedEvents === 'function' ? e.getCoalescedEvents() : null
      const events = list && list.length ? list : [e]

      events.forEach((ev) => {
        const [x, y] = localPoint(ev)
        const t = clock()
        const d = Math.hypot(x - drawing.x, y - drawing.y)

        if (d < 0.6) return

        const speed = d / Math.max(1, t - drawing.t)
        const w = clamp(2.5 - speed * 0.8, 0.8, 2.5)

        trail.push({ x0: drawing.x, y0: drawing.y, x1: x, y1: y, w, t })
        if (trail.length > 400) trail.splice(0, trail.length - 400)

        // Écrit vite : une étincelle de temps en temps, lancée vers l'arrière du geste, jamais plus de dix à la fois.
        if (speed > SPARK_SPEED && t - lastSpark > SPARK_GAP && sparks.length < MAX_WRITE_SPARKS && Math.random() < Math.min(0.6, (speed - SPARK_SPEED) * 0.22)) {
          const back = Math.atan2(drawing.y - y, drawing.x - x) + (Math.random() - 0.5) * 0.9
          const v = 0.12 + Math.random() * 0.22

          lastSpark = t
          sparks.push({ x, y, vx: Math.cos(back) * v, vy: Math.sin(back) * v - 0.08, size: 0.8 + Math.random() * 0.7, age: 0, life: 240 + Math.random() * 180 })
        }

        drawing.x = x
        drawing.y = y
        drawing.t = t
      })

      startLoop()
    } catch (err) {}
  }

  // La longueur de la signature (somme des segments de tous les tracés), lue dans le pavé lui-même.
  function inkLength () {
    try {
      const data = pad && typeof pad.toData === 'function' ? pad.toData() : []
      let sum = 0

      data.forEach((stroke) => {
        const pts = (stroke && stroke.points) || []

        for (let i = 1; i < pts.length; i++) sum += Math.hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
      })

      return sum
    } catch (e) {
      return 0
    }
  }

  function clearCourse () {
    courseTimers.forEach((id) => clearTimeout(id))
    courseTimers = []
  }

  // Vider la rainure : un nouveau trait, Effacer, un autre mode. Le remplissage se retire en douceur (transition CSS).
  function stopCourse () {
    clearCourse()
    if (padEl) padEl.classList.remove('is-charging', 'is-taken')
  }

  // Les étincelles du bout de la rainure, lancées vers le haut et la droite, sur le calque du trait frais.
  function endSparks () {
    try {
      if (!charge || !heat || !g || reduced() || !fit()) return

      const cr = charge.getBoundingClientRect()
      const hr = heat.getBoundingClientRect()

      if (!cr.width) return

      const x = cr.right - hr.left - 2
      const y = cr.top - hr.top + cr.height / 2

      for (let i = 0; i < END_SPARKS; i++) {
        const a = -Math.PI * (0.18 + Math.random() * 0.5)
        const v = 0.1 + Math.random() * 0.17

        sparks.push({ x, y, vx: Math.cos(a) * v, vy: Math.sin(a) * v, size: 0.8 + Math.random() * 0.8, age: 0, life: 300 + Math.random() * 220 })
      }

      soundGrain(0.45, 0.7)
      startLoop()
    } catch (e) {}
  }

  // La charge court dans la rainure (is-charging), puis la rainure garde sa teinte et l'état s'écrit (is-taken). Mouvement
  // réduit : l'état final tout de suite, sans course ni étincelle.
  function runCourse () {
    if (!padEl) return

    clearCourse()
    padEl.classList.remove('is-charging', 'is-taken')

    if (reduced()) {
      padEl.classList.add('is-taken')
      tell(onTaken)

      return
    }

    const p = col || palette()
    const time = clamp(p.course || COURSE_TIME, 300, 2000)

    void padEl.offsetWidth
    padEl.classList.add('is-charging')
    courseTimers.push(setTimeout(endSparks, time * 0.74))
    courseTimers.push(setTimeout(() => {
      if (dead || !padEl) return
      padEl.classList.add('is-taken')
      padEl.classList.remove('is-charging')
      tell(onTaken)
    }, time))
  }

  function onUp (e) {
    if (!drawing || (e && e.pointerId !== drawing.id)) return

    drawing = null
    if (padEl) padEl.classList.remove('is-inking')
    clearTimeout(restTimer)
    restTimer = setTimeout(() => {
      if (dead || drawing) return

      const length = inkLength()

      if (length < minLength) {
        lit = false
        tell(onShort)

        return
      }

      if (!lit) {
        lit = true
        runCourse()
      }
    }, REST_DELAY)
  }

  // keep : garder la rainure prise (la validation part avec elle) ; sinon elle se vide.
  function cancel (force = false, keep = false) {
    try {
      drawing = null
      clearTimeout(restTimer)
      if (padEl) padEl.classList.remove('is-inking')

      if (keep) {
        clearCourse()
      } else {
        lit = false
        stopCourse()
      }

      if (force) {
        trail = []
        sparks = []
        ghost = null
        stopLoop()
        wipe()
      }
    } catch (e) {}
  }

  function erase () {
    tell(onCleared)

    try {
      cancel(false)
      lit = false
      trail = []
      sparks = []

      if (reduced() || !g || !canvas || !fit()) return

      col = palette()

      // L'empreinte : la signature lue (jamais modifiée), recolorée dans un canevas à part.
      const cr = canvas.getBoundingClientRect()
      const hr = heat.getBoundingClientRect()

      if (!cr.width || !cr.height) return

      const stamp = document.createElement('canvas')

      stamp.className = 'lz-fx-stamp'

      const sg = context(stamp)

      if (!sg) return

      stamp.width = Math.round(cr.width * size.ratio)
      stamp.height = Math.round(cr.height * size.ratio)
      sg.drawImage(canvas, 0, 0, stamp.width, stamp.height)
      sg.globalCompositeOperation = 'source-in'
      sg.fillStyle = col.glow
      sg.fillRect(0, 0, stamp.width, stamp.height)

      ghost = { image: stamp, x: cr.left - hr.left, y: cr.top - hr.top, w: cr.width, h: cr.height, t: clock() }
      startLoop()
    } catch (e) {
      ghost = null
    }
  }

  // strength : 0 à 1 (par défaut 1, la décharge entière).
  function discharge (strength = 1) {
    try {
      if (reduced()) return

      const s = typeof strength === 'number' && isFinite(strength) ? clamp(strength, 0, 1) : 1

      cancel(true, true)

      const target = padEl || heat

      if (!target || !target.isConnected) return

      const rect = target.getBoundingClientRect()
      const radius = parseFloat(getComputedStyle(target).borderTopLeftRadius) || 0

      soundChime(s)
      burst(rect, radius, s)
    } catch (e) {}
  }

  function destroy () {
    if (dead) return

    try {
      cancel(true)
    } catch (e) {}

    dead = true
    handlers.forEach((off) => { try { off() } catch (e) {} })
    handlers.length = 0
  }

  try {
    if (canvas) {
      on(canvas, 'pointerdown', onDown, { passive: true })
      on(window, 'pointermove', onMove, { passive: true })
      on(window, 'pointerup', onUp, { passive: true })
      on(window, 'pointercancel', onUp, { passive: true })
    }
  } catch (e) {}

  return { cancel, erase, discharge, destroy }
}
