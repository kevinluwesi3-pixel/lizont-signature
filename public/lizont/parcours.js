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
    fields.forEach(function (f) {
      if (f.required && empty(values[f.uuid])) remaining += 1
    })
    var open = !!vm.isFormVisible && body.classList.contains('lz-started')
    var state = [remaining, open].join('|')
    if (state === last) return
    last = state
    if (count) count.textContent = countText(remaining)
    body.classList.toggle('lz-form-open', open)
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

  function tick () {
    try { tickForm() } catch (e) {}
    try { tickMarks() } catch (e) {}
  }

  setInterval(tick, 250)
  window.addEventListener('resize', tick)
  tick()
})()
