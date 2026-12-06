// Lizont (#1007) : le parcours du signataire autour du formulaire de DocuSeal (Vue compilé). Ce fichier LIT l'état du
// formulaire pour tenir la colonne (étapes), la barre du bas (compte des champs) et les repères de marge ; il ne
// change jamais une valeur ni une étape du formulaire. Sans accès à cet état (version de DocuSeal changée), la page
// garde ce que le serveur a écrit et le formulaire marche comme avant.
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

  var SIGN = { signature: true, initials: true }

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
  var steps = Array.prototype.slice.call(document.querySelectorAll('.lz-step'))
  var last = ''

  function countText (n) {
    if (n === 0) return 'Tout est rempli'
    return n === 1 ? '1 champ à compléter' : n + ' champs à compléter'
  }

  function tickForm () {
    var vm = form()
    if (!vm) return
    var fields = [].concat.apply([], vm.stepFields)
    var values = vm.values || {}
    var remaining = 0
    var docLeft = 0
    var signLeft = 0
    fields.forEach(function (f) {
      if (!f.required || !empty(values[f.uuid])) return
      remaining += 1
      if (SIGN[f.type]) signLeft += 1; else docLeft += 1
    })
    var current = vm.currentField
    var open = !!vm.isFormVisible && body.classList.contains('lz-started')
    var on = current ? (SIGN[current.type] ? 'signature' : 'document') : ''
    var state = [remaining, docLeft, signLeft, open, on, !!vm.isCompleted].join('|')
    if (state === last) return
    last = state
    if (count) count.textContent = countText(remaining)
    body.classList.toggle('lz-form-open', open)
    body.classList.toggle('lz-signing', open && on === 'signature')
    steps.forEach(function (li) {
      var k = li.getAttribute('data-step')
      var done = vm.isCompleted || (k === 'document' ? docLeft === 0 : signLeft === 0)
      li.classList.toggle('is-done', done)
      li.classList.toggle('is-current', !done && (on === k || (!on && k === 'document')))
      if (!done && on === k) li.setAttribute('aria-current', 'step'); else li.removeAttribute('aria-current')
    })
  }

  // Les repères de marge : un point par champ de CE signataire, à sa hauteur, à droite de la page. Plein tant qu'il
  // reste à remplir, cerclé quand il est rempli. Lus sur les cadres que DocuSeal pose (role=button = à remplir par
  // ce signataire ; bg-opacity-80 = vide et pas en cours).
  function tickMarks () {
    var pages = document.querySelectorAll('page-container')
    for (var i = 0; i < pages.length; i++) {
      var page = pages[i]
      var areas = page.querySelectorAll('.field-area[role="button"], .field-area.cursor-pointer')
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
        var kind = a.classList.contains('field-area-active') ? 'active' : (a.classList.contains('bg-opacity-80') ? 'todo' : 'done')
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

  // Le bouton du formulaire (« Commencer maintenant », « Continuer »…) est posé à droite de la barre par la feuille de
  // style ; sa largeur réserve la place à côté du compte.
  function tickCta () {
    var cta = document.getElementById('expand_form_button')
    var slot = document.getElementById('lz_cta_slot')
    if (!slot) return
    var w = cta && cta.getClientRects().length ? cta.getBoundingClientRect().width : 0
    slot.style.width = w ? Math.ceil(w + 8) + 'px' : '0px'
  }

  function tick () {
    try { tickForm() } catch (e) {}
    try { tickMarks() } catch (e) {}
    try { tickCta() } catch (e) {}
  }

  setInterval(tick, 250)
  window.addEventListener('resize', tick)
  tick()
})()
