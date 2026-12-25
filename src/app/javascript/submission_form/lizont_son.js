// Lizont (#1312) : les sons du pavé de signature, synthétisés en Web Audio (aucun fichier). Trois sons seulement :
//   - touch() : un toucher doux quand la pointe se pose ;
//   - chime() : une petite note de réussite à la validation ;
//   - grain(force, pan) : un grain très court quand une étincelle rebondit.
// Tout est borné : un toucher toutes les 90 ms au plus, des grains espacés de 26 ms et dix par seconde au plus, six voix
// en même temps au plus. Rien ne joue en continu. Le mouvement réduit coupe tout, relu à chaque appel.
// Le contexte audio n'est créé qu'au premier geste (les navigateurs l'exigent) et partagé par les deux pavés : il n'est
// jamais fermé, pour que la note de la validation finisse même si la fenêtre se ferme.

const MAX_VOICES = 6
const TOUCH_GAP = 90
const GRAIN_GAP = 26
const GRAIN_PER_SECOND = 10

let engine = null
let bus = null
let noise = null
let playing = 0
let touchAt = 0
let grainAt = 0
let grainTimes = []

function reduced () {
  try {
    return !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches)
  } catch (e) {
    return false
  }
}

function now () {
  return (window.performance && performance.now()) || Date.now()
}

// Le contexte, créé ou réveillé au besoin ; null si le navigateur n'a pas Web Audio ou si le mouvement est réduit.
function audio () {
  if (reduced()) return null

  try {
    if (!engine) {
      const Ctor = window.AudioContext || window.webkitAudioContext

      if (!Ctor) return null

      engine = new Ctor()

      // Une sortie commune : un gain bas, puis le compresseur de Web Audio tel quel (réglages par défaut), qui évite qu'une rafale ne sature.
      const level = engine.createGain()
      const guard = engine.createDynamicsCompressor()

      level.gain.value = 0.5
      level.connect(guard)
      guard.connect(engine.destination)
      bus = level
    }

    if (engine.state === 'suspended') engine.resume().catch(() => {})

    return engine.state === 'closed' ? null : engine
  } catch (e) {
    return null
  }
}

// Huit dixièmes de seconde de souffle blanc, tirée une fois ; les grains en lisent un morceau au hasard.
function hissBuffer (ac) {
  if (noise) return noise

  const length = Math.round(ac.sampleRate * 0.8)
  const buffer = ac.createBuffer(1, length, ac.sampleRate)
  const data = buffer.getChannelData(0)

  for (let i = 0; i < length; i++) data[i] = Math.random() * 2 - 1

  noise = buffer

  return noise
}

// Une voix compte jusqu'à la fin de sa source ; au-delà de MAX_VOICES, le son est simplement sauté.
function claim (source) {
  playing += 1

  let done = false

  source.onended = () => {
    if (done) return
    done = true
    playing = Math.max(0, playing - 1)
  }
}

// L'enveloppe : montée linéaire courte, descente exponentielle jusqu'au silence.
function envelope (param, t, peak, attack, decay) {
  param.cancelScheduledValues(t)
  param.setValueAtTime(0.0001, t)
  param.linearRampToValueAtTime(peak, t + attack)
  param.exponentialRampToValueAtTime(0.0001, t + attack + decay)
}

export function touch () {
  const ac = audio()

  if (!ac || playing >= MAX_VOICES) return

  const t = now()

  if (t - touchAt < TOUCH_GAP) return
  touchAt = t

  try {
    const at = ac.currentTime + 0.005
    const osc = ac.createOscillator()
    const tone = ac.createBiquadFilter()
    const amp = ac.createGain()

    osc.type = 'sine'
    osc.frequency.setValueAtTime(610, at)
    osc.frequency.exponentialRampToValueAtTime(430, at + 0.07)
    tone.type = 'lowpass'
    tone.frequency.value = 2200
    envelope(amp.gain, at, 0.05, 0.004, 0.085)
    osc.connect(tone)
    tone.connect(amp)
    amp.connect(bus)
    claim(osc)
    osc.start(at)
    osc.stop(at + 0.11)
  } catch (e) {}
}

// Deux notes qui montent (mi puis si, une quinte), chacune doublée d'un sinus à l'octave, très douce, moins d'une
// demi-seconde en tout.
export function chime (strength = 1) {
  const ac = audio()

  if (!ac) return

  try {
    const level = 0.045 + 0.03 * Math.max(0, Math.min(1, strength))
    const tone = ac.createBiquadFilter()

    tone.type = 'lowpass'
    tone.frequency.value = 4600
    tone.connect(bus)

    const notes = [[659.25, 0], [987.77, 0.075]]

    notes.forEach(([freq, delay]) => {
      if (playing >= MAX_VOICES) return

      const at = ac.currentTime + 0.01 + delay
      const body = ac.createOscillator()
      const shine = ac.createOscillator()
      const amp = ac.createGain()
      const shineAmp = ac.createGain()

      body.type = 'triangle'
      body.frequency.value = freq
      shine.type = 'sine'
      shine.frequency.value = freq * 2
      shineAmp.gain.value = 0.22
      envelope(amp.gain, at, level, 0.006, 0.36)
      body.connect(amp)
      shine.connect(shineAmp)
      shineAmp.connect(amp)
      amp.connect(tone)
      claim(body)
      body.start(at)
      shine.start(at)
      body.stop(at + 0.42)
      shine.stop(at + 0.42)
    })
  } catch (e) {}
}

// force : 0 à 1 (la vitesse du rebond) ; pan : -1 (gauche) à 1 (droite).
export function grain (force = 0.5, pan = 0) {
  const ac = audio()

  if (!ac || playing >= MAX_VOICES) return

  const t = now()

  if (t - grainAt < GRAIN_GAP) return

  grainTimes = grainTimes.filter((at) => t - at < 1000)

  if (grainTimes.length >= GRAIN_PER_SECOND) return

  grainAt = t
  grainTimes.push(t)

  try {
    const at = ac.currentTime + 0.003
    const k = Math.max(0, Math.min(1, force))
    const src = ac.createBufferSource()
    const band = ac.createBiquadFilter()
    const amp = ac.createGain()
    const buffer = hissBuffer(ac)

    src.buffer = buffer
    band.type = 'bandpass'
    band.frequency.value = 1900 + Math.random() * 2500
    band.Q.value = 5
    envelope(amp.gain, at, 0.01 + 0.028 * k, 0.002, 0.026 + 0.012 * k)
    src.connect(band)
    band.connect(amp)

    if (ac.createStereoPanner) {
      const side = ac.createStereoPanner()

      side.pan.value = Math.max(-1, Math.min(1, pan)) * 0.7
      amp.connect(side)
      side.connect(bus)
    } else {
      amp.connect(bus)
    }

    claim(src)
    src.start(at, Math.random() * (buffer.duration - 0.06), 0.05)
  } catch (e) {}
}
