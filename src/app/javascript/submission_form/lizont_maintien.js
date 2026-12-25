// Lizont (#1312) : « Restez appuyé pour signer ». Le bouton final de la fenêtre de signature ne part plus au simple
// clic : on le garde enfoncé (doigt, souris, Espace ou Entrée). Pendant le maintien, onHold(avancée, fermeté) est
// appelé à chaque image : la vague de la librairie se rassemble sous le bouton (lizont_vague.js), un fin liseré dit la
// durée ; lâché avant la fin, onRelease() (la vague se replie) et rien ne part ; arrivé au bout, onDone() (la vague part)
// et, au même instant, la signature part par le chemin de toujours (requestSubmit du formulaire avec ce bouton :
// submitStep de form.vue, le moteur reçoit exactement la même chose).
// Fermeté (0 à 1, 0,5 = un appui ordinaire) : la pression d'un stylet, sinon la taille du contact d'un doigt quand
// l'écran la donne ; un appui plus ferme dure un peu plus et rassemble plus profond.
// Une activation sans maintien possible (lecteur d'écran, commande vocale : un « click » qui n'a été précédé d'aucun
// appui sur le bouton, le bouton ayant le focus) passe par une confirmation : le premier clic arme (« Touchez encore
// pour signer »), le second, dans les 8 s, signe. Entrée dans un champ de texte ne signe jamais.
// Durées : --lz-hold-time et --lz-hold-release (signature.tokens.css).

function holdMs () {
  const v = getComputedStyle(document.documentElement).getPropertyValue('--lz-hold-time').trim()

  if (!v) return 1200

  return v.endsWith('ms') ? parseFloat(v) : parseFloat(v) * 1000
}

// el : le bouton submit ; onState(state) : 'idle' | 'holding' | 'held' | 'confirm' | 'early' ; onDone(rect) : juste
// avant l'envoi, avec la place du bouton (la vague de la fin en part).
export function attachHold (el, { onState = () => {}, onDone = () => {}, onHold = () => {}, onRelease = () => {} } = {}) {
  let active = false
  let timer = 0
  let firm = 0.5
  let t0 = 0
  let length = 0
  let armedUntil = 0
  let pressed = false
  let sending = false
  let pointerId = null
  let startRect = null

  const set = (state) => onState(state)

  function submit () {
    sending = true

    const rect = el.getBoundingClientRect()

    onDone({ x: rect.left, y: rect.top, w: rect.width, h: rect.height })

    if (navigator.vibrate) {
      try { navigator.vibrate(18) } catch (e) {}
    }

    const form = el.form

    if (form && typeof form.requestSubmit === 'function') {
      form.requestSubmit(el)
    } else {
      el.dataset.lzHoldPass = '1'
      el.click()
      delete el.dataset.lzHoldPass
    }
  }

  // La fermeté d'un appui : pression d'un stylet, sinon taille du contact (doigt), sinon un appui ordinaire.
  function firmness (e) {
    if (!e) return 0.5
    if (e.pointerType === 'pen' && e.pressure > 0) return Math.min(1, e.pressure)

    const size = Math.max(e.width || 0, e.height || 0)

    if (e.pointerType === 'touch' && size > 2) return Math.max(0, Math.min(1, (size - 18) / 36))
    if (e.pointerType === 'touch' && e.pressure > 0 && e.pressure !== 0.5) return Math.min(1, e.pressure)

    return 0.5
  }

  function step () {
    if (!timer) return

    const p = Math.min(1, (performance.now() - t0) / length)

    el.style.setProperty('--lz-hold-p', p.toFixed(4))
    onHold(p, firm)

    if (p >= 1) {
      timer = 0
      el.classList.remove('is-holding')
      el.classList.add('is-held')
      set('held')
      submit()
    } else {
      timer = requestAnimationFrame(step)
    }
  }

  function start (e) {
    if (!active || el.disabled || timer || sending) return

    firm = firmness(e)
    length = holdMs() * (0.9 + 0.3 * firm)
    t0 = performance.now()
    el.classList.remove('is-held')
    el.classList.add('is-holding')
    el.style.setProperty('--lz-hold-p', '0')
    set('holding')
    onHold(0, firm)
    timer = requestAnimationFrame(step)
  }

  function release () {
    if (!timer) return

    cancelAnimationFrame(timer)
    timer = 0
    el.classList.remove('is-holding')
    el.style.setProperty('--lz-hold-p', '0')
    set('early')
    onRelease()
  }

  const onPointerDown = (e) => {
    if (!active || (e.pointerType === 'mouse' && e.button !== 0)) return

    pressed = true
    pointerId = e.pointerId
    startRect = el.getBoundingClientRect()

    try { el.setPointerCapture(e.pointerId) } catch (err) {}

    start(e)
  }

  const onPointerUp = (e) => {
    if (e.pointerId !== pointerId) return

    pointerId = null
    release()
  }

  // Le doigt glisse hors du bouton : comme un relâché.
  const onPointerMove = (e) => {
    if (e.pointerId !== pointerId || !startRect) return

    // Un doigt qui s'écrase en cours d'appui le rend plus ferme.
    firm = Math.max(firm, firmness(e))

    const m = 24

    if (e.clientX < startRect.left - m || e.clientX > startRect.right + m || e.clientY < startRect.top - m || e.clientY > startRect.bottom + m) {
      pointerId = null
      release()
    }
  }

  const onKeyDown = (e) => {
    if (!active || (e.key !== 'Enter' && e.key !== ' ')) return

    e.preventDefault()

    if (!e.repeat) start(null)
  }

  const onKeyUp = (e) => {
    if (e.key !== 'Enter' && e.key !== ' ') return

    e.preventDefault()
    release()
  }

  // Le clic natif ne signe plus. Un clic sans appui préalable (lecteur d'écran) arme puis confirme.
  const onClick = (e) => {
    if (!active || el.dataset.lzHoldPass) return

    e.preventDefault()
    e.stopPropagation()

    if (pressed) {
      pressed = false

      return
    }

    // Entrée dans un champ de la fenêtre (le navigateur « clique » alors le bouton d'envoi) ne signe jamais, ni ne
    // prépare la confirmation : seul le maintien signe. Le clic sans appui d'un lecteur d'écran, lui, vient du bouton
    // lui-même (il a le focus).
    const focus = document.activeElement

    if (focus && focus !== el && el.form && el.form.contains(focus) && focus.matches('input, textarea, select')) return

    if (sending || el.disabled) return

    if (Date.now() < armedUntil) {
      armedUntil = 0
      set('held')
      submit()
    } else {
      armedUntil = Date.now() + 8000
      set('confirm')
      setTimeout(() => {
        if (armedUntil && Date.now() >= armedUntil) {
          armedUntil = 0
          set('idle')
        }
      }, 8100)
    }
  }

  const onContext = (e) => {
    if (active && (timer || pointerId !== null)) e.preventDefault()
  }

  el.addEventListener('pointerdown', onPointerDown)
  el.addEventListener('pointerup', onPointerUp)
  el.addEventListener('pointercancel', onPointerUp)
  el.addEventListener('lostpointercapture', onPointerUp)
  el.addEventListener('pointermove', onPointerMove)
  el.addEventListener('keydown', onKeyDown)
  el.addEventListener('keyup', onKeyUp)
  el.addEventListener('blur', release)
  el.addEventListener('click', onClick, true)
  el.addEventListener('contextmenu', onContext)

  return {
    // Seulement sur la fenêtre de signature ; ailleurs, le bouton reste un bouton.
    setActive (on) {
      active = !!on
      el.classList.toggle('lz-btn-hold', active)

      if (!active) {
        release()
        el.classList.remove('is-held')
      }
    },
    // Après un envoi refusé (champ manquant, réseau) : le bouton redevient prêt.
    reset () {
      sending = false
      pressed = false
      armedUntil = 0
      cancelAnimationFrame(timer)
      timer = 0
      el.style.setProperty('--lz-hold-p', '0')
      el.classList.remove('is-holding', 'is-held')
      set('idle')
    },
    destroy () {
      cancelAnimationFrame(timer)
      el.removeEventListener('pointerdown', onPointerDown)
      el.removeEventListener('pointerup', onPointerUp)
      el.removeEventListener('pointercancel', onPointerUp)
      el.removeEventListener('lostpointercapture', onPointerUp)
      el.removeEventListener('pointermove', onPointerMove)
      el.removeEventListener('keydown', onKeyDown)
      el.removeEventListener('keyup', onKeyUp)
      el.removeEventListener('blur', release)
      el.removeEventListener('click', onClick, true)
      el.removeEventListener('contextmenu', onContext)
    }
  }
}
