// Lizont (#1007, #1010) : le parcours du signataire autour du formulaire de DocuSeal. Ce fichier LIT l'état du
// formulaire pour tenir le compte des champs de la barre du bas et les repères de marge ; il ne change jamais une
// valeur ni une étape. L'action de la barre est posée par le formulaire lui-même (form.vue recompilé, #lz_cta).
// Sans accès à cet état (version de DocuSeal changée), la page garde ce que le serveur a écrit.
(function () {
  'use strict'

  var body = document.body
  var arrival = document.getElementById('lz_arrival')
  var key = arrival ? 'lz-started:' + arrival.getAttribute('data-slug') : null

  function start () {
    body.classList.add('lz-started')
    try { if (key) sessionStorage.setItem(key, '1') } catch (e) {}
    window.scrollTo(0, 0)
  }

  if (!arrival) {
    body.classList.add('lz-started')
  } else {
    var seen = false
    try { seen = key && sessionStorage.getItem(key) === '1' } catch (e) {}
    if (seen) start()
    var button = document.getElementById('lz_start')
    if (button) button.addEventListener('click', start)
  }

  function empty (v) {
    return v === null || v === undefined || v === '' || (Array.isArray(v) && v.length === 0)
  }

  function form () {
    var host = document.querySelector('submission-form')
    var app = host && host.app
    // Vue 3 en production : le composant racine se lit sur le nœud monté (app._instance n'existe qu'en développement).
    var inst = app && ((app._container && app._container._vnode && app._container._vnode.component) || app._instance)
    return inst && inst.proxy && Array.isArray(inst.proxy.stepFields) ? inst.proxy : null
  }

  var count = document.getElementById('lz_count')
  var bar = document.querySelector('.lz-bar')
  var last = ''

  function countText (n) {
    // #1202 : avant la signature, comme chez Yousign, on lit jusqu'en bas ; pendant la signature, l'encre se pose.
    if (body.classList.contains('lz-sealing')) return 'Signature en cours…'
    if (body.classList.contains('lz-unread')) return 'Lisez le document jusqu\'à la fin pour signer'
    if (n === 0) return 'Tout est rempli'
    return n === 1 ? '1 champ à compléter' : n + ' champs à compléter'
  }

  function tickForm () {
    var vm = form()
    if (!vm) return
    var fields = [].concat.apply([], vm.stepFields)
    var values = vm.values || {}
    var remaining = 0
    var required = 0
    var signLeft = 0
    fields.forEach(function (f) {
      if (!f.required) return
      required += 1
      if (empty(values[f.uuid])) {
        remaining += 1
        if (f.type === 'signature' || f.type === 'initials') signLeft += 1
      }
    })
    var open = !!vm.isFormVisible && body.classList.contains('lz-started')
    var state = [remaining, required, open, body.classList.contains('lz-unread'), body.classList.contains('lz-sealing')].join('|')
    if (state === last) return
    last = state
    if (count) count.textContent = countText(remaining)
    body.classList.toggle('lz-form-open', open)
    // #1202 : la progression du trait en haut de la barre (signature.css, .lz-bar::before) et l'état « tout est rempli ».
    var done = required > 0 ? (required - remaining) / required : 0
    if (bar) bar.style.setProperty('--lz-progress', String(Math.max(0, Math.min(1, done))))
    body.classList.toggle('lz-all-done', required > 0 && remaining === 0)
    tickSteps(remaining - signLeft, remaining)
  }

  // #1204 : les trois étapes de la colonne (lire, compléter, signer) : faite, en cours ou à venir.
  function tickSteps (otherLeft, allLeft) {
    var list = document.getElementById('lz_steps')
    if (!list) return
    var read = !body.classList.contains('lz-unread')
    var sealing = body.classList.contains('lz-sealing')
    var filled = otherLeft <= 0
    var signed = sealing || allLeft <= 0
    var states = { read: read ? 'done' : 'current', fill: !read ? 'next' : (filled ? 'done' : 'current'), sign: signed ? 'done' : (read && filled ? 'current' : 'next') }
    Array.prototype.forEach.call(list.querySelectorAll('.lz-step'), function (li) {
      var st = states[li.getAttribute('data-step')] || 'next'
      if (li.getAttribute('data-state') !== st) li.setAttribute('data-state', st)
      if (st === 'current') li.setAttribute('aria-current', 'step'); else li.removeAttribute('aria-current')
    })
    var note = list.querySelector('[data-note="fill"]')
    if (note) note.textContent = filled ? (read ? 'C\'est fait' : 'Rien à remplir pour vous') : (otherLeft === 1 ? '1 champ à remplir' : otherLeft + ' champs à remplir')
  }

  // Les repères de marge : un point par champ de CE signataire, à sa hauteur, à droite de la page. Plein tant qu'il
  // reste à remplir, cerclé quand il est rempli. Lus sur les classes que pose area.vue (lz-area-todo, -active, -done).
  function tickMarks () {
    var pages = document.querySelectorAll('page-container')
    for (var i = 0; i < pages.length; i++) {
      var page = pages[i]
      var areas = page.querySelectorAll('.field-area.lz-area')
      var rail = page.querySelector(':scope > .lz-marks')
      if (!areas.length) { if (rail) rail.remove(); continue }
      if (!rail) {
        rail = document.createElement('div')
        rail.className = 'lz-marks'
        rail.setAttribute('aria-hidden', 'true')
        page.appendChild(rail)
      }
      var h = page.clientHeight || 1
      var sig = []
      var rows = []
      for (var j = 0; j < areas.length; j++) {
        var a = areas[j]
        var top = (a.offsetTop + a.offsetHeight / 2) / h * 100
        var kind = a.classList.contains('lz-area-active') ? 'active' : (a.classList.contains('lz-area-done') ? 'done' : 'todo')
        rows.push({ top: top, kind: kind, el: a })
        sig.push(top.toFixed(1) + kind)
      }
      var s = sig.join(',')
      if (rail.getAttribute('data-sig') === s) continue
      rail.setAttribute('data-sig', s)
      rail.textContent = ''
      rows.forEach(function (r) {
        var dot = document.createElement('span')
        dot.className = 'lz-mark is-' + r.kind
        dot.style.top = r.top + '%'
        dot.addEventListener('click', function () { r.el.click() })
        rail.appendChild(dot)
      })
    }
  }

  // #1202 : les messages de validation du navigateur en français, quelle que soit sa langue (un Chrome en anglais disait
  // « Please fill out this field » sur un contrat en français). Un message déjà posé par le formulaire reste le sien.
  function frenchMessage (el) {
    var v = el.validity
    if (!v) return ''
    if (v.valueMissing) {
      if (el.type === 'checkbox') return 'Cochez la case pour continuer.'
      if (el.type === 'radio') return 'Choisissez une réponse pour continuer.'
      if (el.type === 'file') return 'Ajoutez un fichier pour continuer.'
      if (el.tagName === 'SELECT') return 'Choisissez une valeur pour continuer.'
      return 'Ce champ est à remplir.'
    }
    if (v.typeMismatch) return el.type === 'email' ? 'Saisissez une adresse e-mail valide.' : 'La valeur saisie n\'est pas valide.'
    if (v.patternMismatch) return el.title || 'Le format attendu n\'est pas respecté.'
    if (v.tooShort) return 'Le texte est trop court.'
    if (v.tooLong) return 'Le texte est trop long.'
    if (v.rangeUnderflow || v.rangeOverflow) return 'La valeur sort des limites permises.'
    if (v.badInput) return 'La valeur saisie n\'est pas valide.'
    return ''
  }

  // Les champs qui portent NOTRE message : revus à chaque passage, car une valeur posée par le formulaire lui-même
  // (« Aujourd'hui » d'une date) n'envoie aucun événement de saisie et le message bloquerait l'envoi.
  var ours = []

  function setOurs (el) {
    var msg = frenchMessage(el)
    if (!msg) return
    el.setCustomValidity(msg)
    if (ours.indexOf(el) < 0) ours.push(el)
  }

  document.addEventListener('invalid', function (e) {
    var el = e.target
    if (!el || !el.setCustomValidity || !el.validity) return
    if (el.validity.customError && ours.indexOf(el) < 0) return
    el.setCustomValidity('')
    setOurs(el)
  }, true)

  function reviewOurs () {
    ours = ours.filter(function (el) {
      if (!el.isConnected) return false
      el.setCustomValidity('')
      if (el.validity.valid) return false
      el.setCustomValidity(frenchMessage(el))
      return true
    })
  }
  document.addEventListener('input', reviewOurs, true)
  document.addEventListener('change', reviewOurs, true)

  // #1202 : la barre de lecture. Le zoom change la largeur du document (les champs sont posés en pourcentage de la page,
  // ils suivent) ; la page en cours est celle qui occupe le milieu de l'écran.
  var doc = document.querySelector('.lz-doc')
  var zoomLabel = document.getElementById('lz_zoom')
  var pageLabel = document.getElementById('lz_page')
  var ZOOMS = [0.75, 0.9, 1, 1.25, 1.5, 2]
  var zoomAt = 2
  function setZoom (i) {
    zoomAt = Math.max(0, Math.min(ZOOMS.length - 1, i))
    if (doc) doc.style.setProperty('--lz-zoom', String(ZOOMS[zoomAt]))
    if (zoomLabel) zoomLabel.textContent = Math.round(ZOOMS[zoomAt] * 100) + ' %'
    var tools = document.querySelectorAll('[data-lz-zoom]')
    for (var k = 0; k < tools.length; k++) {
      var step = Number(tools[k].getAttribute('data-lz-zoom'))
      tools[k].disabled = step < 0 ? zoomAt === 0 : zoomAt === ZOOMS.length - 1
    }
  }
  document.addEventListener('click', function (e) {
    var btn = e.target && e.target.closest && e.target.closest('[data-lz-zoom]')
    if (!btn) return
    e.preventDefault()
    setZoom(zoomAt + Number(btn.getAttribute('data-lz-zoom')))
  })
  setZoom(zoomAt)

  var lastPage = ''
  function tickPage () {
    if (!pageLabel) return
    var pages = document.querySelectorAll('.lz-doc page-container')
    if (!pages.length) return
    var mid = window.innerHeight / 2
    var current = 1
    var tops = []
    for (var i = 0; i < pages.length; i++) {
      var r = pages[i].getBoundingClientRect()
      tops.push(r.top)
      if (r.top <= mid) current = i + 1
    }
    // #1312 : en double page, deux pages ont le même haut : « Pages 1 et 2 sur 4 ».
    var pair = current > 1 && Math.abs(tops[current - 1] - tops[current - 2]) < 2
    var text = pair ? 'Pages ' + (current - 1) + ' et ' + current + ' sur ' + pages.length : 'Page ' + current + ' sur ' + pages.length
    if (text !== lastPage) { lastPage = text; pageLabel.textContent = text }
  }
  document.addEventListener('scroll', function () { try { tickPage() } catch (e) {} }, { capture: true, passive: true })

  function tick () {
    try { tickPage() } catch (e) {}
    try { if (ours.length) reviewOurs() } catch (e) {}
    try { tickForm() } catch (e) {}
    try { tickMarks() } catch (e) {}
  }

  setInterval(tick, 250)
  window.addEventListener('resize', tick)
  tick()
})()
