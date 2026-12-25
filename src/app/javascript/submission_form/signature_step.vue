<template>
  <div
    dir="auto"
    class="lz-sign"
  >
    <!-- Lizont (#1010) : la fenêtre de signature refaite. Trois façons de signer en sélecteur segmenté à largeurs égales
         (Dessiner, Taper, Importer : seulement celles que le champ accepte), un pavé unique avec « Effacer », puis le
         bouton « Signer » du formulaire. Le moteur ne change pas : même canevas (SignaturePad), même signature tapée
         (#1202 : six écritures au choix, lizont_ink.js, dessinées sur le canevas), même envoi (submit plus bas). Plus de code QR.
         #1202 : la même fenêtre remplit tous les cadres de signature du signataire et pose ses initiales (submitInitials). -->
    <header class="lz-sign-head">
      <h2 class="lz-sign-title">
        Il ne vous reste plus qu'à signer
      </h2>
      <p class="lz-sign-sub">
        {{ placesText }}
      </p>
    </header>
    <div
      v-if="field.description"
      :id="field.uuid + '-desc'"
      dir="auto"
      class="lz-sign-desc field-description-text"
    >
      <MarkdownContent :string="field.description" />
    </div>
    <AppearsOn :field="field" />
    <input
      :value="modelValue || computedPreviousValue"
      type="hidden"
      :name="`values[${field.uuid}]`"
    >
    <FileDropzone
      v-if="format === 'upload' && !hasSaved"
      :message="'Importer votre signature'"
      :submitter-slug="submitterSlug"
      :dry-run="dryRun"
      :accept="'image/*'"
      @upload="[$emit('attached', $event[0]), $emit('update:model-value', $event[0].uuid)]"
    />
    <div v-else>
      <div
        v-if="!hasSaved && modes.length > 1"
        class="lz-segmented"
        role="tablist"
        aria-label="Façon de signer"
        :style="{ '--lz-seg-count': modes.length, '--lz-seg-index': Math.max(0, modes.findIndex((m) => m.key === mode)) }"
      >
        <span
          class="lz-segmented-thumb"
          aria-hidden="true"
        />
        <button
          v-for="m in modes"
          :id="m.key === 'type' ? 'type_text_button' : undefined"
          :key="m.key"
          type="button"
          role="tab"
          class="lz-segmented-item"
          :class="{ 'is-active': mode === m.key }"
          :aria-selected="mode === m.key ? 'true' : 'false'"
          @click="setMode(m.key)"
        >
          {{ m.label }}
        </button>
      </div>
      <div
        ref="padEl"
        class="lz-pad select-none"
        :class="{ 'is-saved': hasSaved, 'is-typed': isTextSignature, 'is-drawing': !hasSaved && mode === 'draw' }"
      >
        <img
          v-if="hasSaved"
          :src="previousValueUrl"
          :alt="field.name || 'Signature'"
          class="lz-pad-image"
        >
        <canvas
          v-show="!hasSaved"
          ref="canvas"
          role="img"
          :aria-label="mode === 'draw' ? 'Zone où dessiner votre signature' : 'Aperçu de votre signature'"
          class="lz-pad-canvas draw-canvas"
          @touchstart.passive="lockSwipe"
          @touchend.passive="unlockSwipe"
          @touchcancel.passive="unlockSwipe"
        />
        <canvas
          v-show="!hasSaved && mode === 'draw'"
          ref="heat"
          class="lz-pad-heat"
          aria-hidden="true"
        />
        <div
          v-if="!hasSaved && (isTextSignature || mode === 'upload')"
          class="lz-pad-cover"
        />
        <span
          class="lz-pad-line"
          aria-hidden="true"
        >
          <span
            ref="charge"
            class="lz-pad-charge"
          />
        </span>
        <p
          v-if="!hasSaved && mode === 'draw' && !isSignatureStarted"
          class="lz-pad-hint"
          aria-hidden="true"
        >
          Dessinez ici, au doigt ou à la souris
        </p>
        <p
          v-if="!hasSaved && mode === 'draw'"
          class="lz-pad-state"
          aria-hidden="true"
        >
          <svg
            viewBox="0 0 16 16"
            fill="none"
            aria-hidden="true"
          >
            <path
              d="M3.5 8.4 6.6 11.3 12.5 4.9"
              stroke="currentColor"
              stroke-width="1.8"
              stroke-linecap="round"
              stroke-linejoin="round"
            />
          </svg>
          Signature prise
        </p>
        <div
          v-if="!hasSaved && mode === 'upload' && !isSignatureStarted"
          class="lz-pad-upload"
        >
          <button
            type="button"
            class="lz-btn lz-btn-secondary upload-image-button"
            @click="$refs.takePhotoInput.click()"
          >
            Choisir une image
          </button>
          <span class="lz-pad-upload-note">PNG ou JPEG, signature sur fond clair</span>
        </div>
        <button
          v-if="!hasSaved && isSignatureStarted && !(isTextSignature && nameLocked)"
          type="button"
          class="lz-pad-clear"
          @click="clearPad"
        >
          Effacer
        </button>
      </div>
      <input
        :key="uploadImageInputKey"
        ref="takePhotoInput"
        type="file"
        hidden
        accept="image/*"
        @change="drawImage"
      >
      <div
        v-if="hasSaved"
        class="lz-pad-foot"
      >
        <span>Signature enregistrée</span>
        <button
          type="button"
          class="lz-link reupload-button"
          @click="remove"
        >
          {{ format === 'upload' ? 'Importer une autre image' : 'Refaire ma signature' }}
        </button>
      </div>
      <!-- Lizont (#1202) : comme chez Yousign, la fenêtre montre d'abord la signature et le bouton ; le nom et les six
           écritures s'ouvrent d'un clic (ouverts d'office si le nom manque). v-show : le champ reste dans la page,
           la signature tapée le relit. -->
      <button
        v-if="isTextSignature && !hasSaved && !showWriting"
        type="button"
        class="lz-link lz-writing-toggle"
        aria-expanded="false"
        @click="openWriting"
      >
        {{ nameLocked ? "Changer d'écriture" : "Changer d'écriture ou de nom" }}
      </button>
      <!-- #1312 : le nom de la signature tapée est celui que l'expéditeur a posé : il ne se change pas (comme chez
           Yousign, en lecture seule) ; seul le choix de l'écriture reste. Le champ reste dans la page pour la relecture. -->
      <div
        v-if="isTextSignature && !hasSaved"
        v-show="showWriting && !nameLocked"
        class="lz-field"
      >
        <label
          for="signature_text_input"
          class="lz-field-label"
        >Votre nom</label>
        <input
          id="signature_text_input"
          ref="textInput"
          class="lz-input"
          :required="field.required && !isSignatureStarted && showWriting"
          :placeholder="field.required ? 'Tapez votre nom' : 'Tapez votre nom (facultatif)'"
          type="text"
          autocomplete="name"
          :readonly="nameLocked"
          @input="updateWrittenSignature"
        >
      </div>
      <!-- Lizont (#1202) : la bibliothèque d'écritures. Chaque carte écrit le nom tapé dans son écriture ; le choix est
           gardé dans le navigateur et sert aussi aux initiales. -->
      <div
        v-if="isTextSignature && !hasSaved && showWriting"
        class="lz-fonts"
        role="radiogroup"
        aria-label="Écriture de la signature"
      >
        <button
          v-for="f in fonts"
          :key="f.key"
          type="button"
          role="radio"
          class="lz-font"
          :class="['lz-font-' + f.key, { 'is-active': f.key === fontKey }]"
          :aria-checked="f.key === fontKey ? 'true' : 'false'"
          :title="f.label"
          @click="setFont(f.key)"
        >
          <span class="lz-font-sample">{{ sampleText }}</span>
          <span class="lz-font-label">{{ f.label }}</span>
        </button>
      </div>
    </div>
    <select
      v-if="withSigningReason && !isOtherReason"
      class="lz-input lz-select"
      :class="{ 'is-empty': !reason }"
      required
      :aria-label="t('select_a_reason')"
      :name="`values[${field.preferences.reason_field_uuid}]`"
      @change="$event.target.value === 'other' ? [reason = '', isOtherReason = true] : $emit('update:reason', $event.target.value)"
    >
      <option
        value=""
        disabled
        :selected="!reason"
      >
        {{ t('select_a_reason') }}
      </option>
      <template v-if="field.preferences?.reasons">
        <option
          v-for="option in field.preferences.reasons"
          :key="option"
          :value="option"
          :selected="reason === option"
        >
          {{ option }}
        </option>
      </template>
      <template v-else>
        <option
          v-for="(label, option) in defaultReasons"
          :key="option"
          :value="option"
          :selected="reason === option"
        >
          {{ label }}
        </option>
        <option value="other">
          {{ t('other') }}
        </option>
      </template>
    </select>
    <input
      v-if="withSigningReason && isOtherReason"
      class="lz-input"
      required
      :name="`values[${field.preferences.reason_field_uuid}]`"
      :aria-label="t('select_a_reason')"
      :placeholder="t('type_here_')"
      :value="reason"
      type="text"
      @input="$emit('update:reason', $event.target.value)"
    >
    <input
      v-if="withSigningReason"
      hidden
      name="with_reason"
      :value="field.preferences.reason_field_uuid"
    >
    <p
      class="lz-sign-legal"
      dir="auto"
    >
      En restant appuyé sur le bouton jusqu’au bout, vous signez électroniquement.{{ stampedText ? ' ' + stampedText : '' }}
      <a
        v-if="withDisclosure"
        href="https://www.docuseal.com/esign-disclosure"
        target="_blank"
        rel="noopener noreferrer"
      >{{ t('electronic_signature_disclosure') }}</a>
    </p>
    <p
      v-if="lzError"
      class="lz-sheet-alert"
      role="alert"
    >
      {{ lzError }}
    </p>
  </div>
</template>

<script>
import { IconReload, IconCamera, IconSignature, IconTextSize, IconArrowsDiagonalMinimize2, IconQrcode, IconX } from '@tabler/icons-vue'
import { cropCanvasAndExportToPNG } from './crop_canvas'
import { isValidSignatureCanvas, isCanvasBlocked } from './validate_signature'
import SignaturePad from 'signature_pad'
import AppearsOn from './appears_on'
import FileDropzone from './dropzone'
import MarkdownContent from './markdown_content'
import { v4 } from 'uuid'
import { attachCharge } from './lizont_charge'
import { SIGNATURE_FONTS, storedFontKey, saveFontKey, loadSignatureFont, loadAllSignatureFonts, loadAllSignatureFontsWhenIdle, drawTypedText, inkColor, inkOnce } from './lizont_ink'

const scale = 3

export default {
  name: 'SignatureStep',
  components: {
    AppearsOn,
    IconReload,
    FileDropzone,
    IconCamera,
    IconQrcode,
    MarkdownContent,
    IconX,
    IconTextSize,
    IconSignature,
    IconArrowsDiagonalMinimize2
  },
  inject: ['baseUrl', 'fetchOptions', 't'],
  props: {
    field: {
      type: Object,
      required: true
    },
    // #1202 : les cadres que cette signature remplit (signatures et initiales du signataire, form.vue lizontSignLast).
    signGroup: {
      type: Array,
      required: false,
      default: () => []
    },
    // #1202 : ce que le moteur pose seul pour ce signataire (form.vue lizontStamped) ; la fenêtre ne le dit que si c'est vrai.
    stamped: {
      type: Object,
      required: false,
      default: () => ({ date: false, mention: false })
    },
    values: {
      type: Object,
      required: true
    },
    requireSigningReason: {
      type: Boolean,
      required: false,
      default: false
    },
    submitter: {
      type: Object,
      required: true
    },
    showFieldNames: {
      type: Boolean,
      required: false,
      default: true
    },
    dryRun: {
      type: Boolean,
      required: false,
      default: false
    },
    withDisclosure: {
      type: Boolean,
      required: false,
      default: false
    },
    withQrButton: {
      type: Boolean,
      required: false,
      default: false
    },
    buttonText: {
      type: String,
      required: false,
      default: 'Submit'
    },
    withTypedSignature: {
      type: Boolean,
      required: false,
      default: true
    },
    rememberSignature: {
      type: Boolean,
      required: false,
      default: false
    },
    attachmentsIndex: {
      type: Object,
      required: false,
      default: () => ({})
    },
    previousValue: {
      type: String,
      required: false,
      default: ''
    },
    prefillData: {
      type: Object,
      required: false,
      default: null
    },
    reason: {
      type: String,
      required: false,
      default: ''
    },
    signatureText: {
      type: String,
      required: false,
      default: ''
    },
    signatureSrc: {
      type: String,
      required: false,
      default: ''
    },
    nativePlatform: {
      type: String,
      required: false,
      default: ''
    },
    modelValue: {
      type: String,
      required: false,
      default: ''
    }
  },
  emits: ['attached', 'update:model-value', 'start', 'minimize', 'update:reason', 'charged'],
  data () {
    return {
      isSignatureStarted: false,
      // #1316 (variante B) : en mode Dessiner, le bouton attend la fin de la charge, la première fois (Effacer la remet).
      chargeReady: false,
      isShowQr: false,
      isOtherReason: false,
      isUsePreviousValue: true,
      isTextSignature: !this.signatureSrc && (!!this.signatureText || this.field.preferences?.format === 'typed' || this.field.preferences?.format === 'typed_or_upload'),
      mode: (!this.signatureSrc && (!!this.signatureText || ['typed', 'typed_or_upload'].includes(this.field.preferences?.format))) ? 'type' : 'draw',
      uploadImageInputKey: Math.random().toString(),
      fontKey: storedFontKey(),
      writingOpen: false,
      lzError: '',
      typedName: ''
    }
  },
  computed: {
    // #1316 (variante B) : le bouton attend la fin de la charge en mode Dessiner (une fois prise, la signature peut être
    // reprise sans le rééteindre ; Effacer le remet en attente).
    waitsForCharge () {
      return this.mode === 'draw' && !this.hasSaved && this.isSignatureStarted && !this.chargeReady
    },
    placesText () {
      const sig = this.signGroup.filter((f) => f.type === 'signature').length || 1
      const ini = this.signGroup.filter((f) => f.type === 'initials').length
      const parts = [sig === 1 ? 'le cadre de signature' : `les ${sig} cadres de signature`]

      if (ini) parts.push(ini === 1 ? 'celui des initiales' : `les ${ini} cadres d'initiales`)

      return `Voici votre signature. Elle remplira ${parts.join(' et ')} du document.`
    },
    fonts () {
      return SIGNATURE_FONTS
    },
    // #1312 : un nom posé par l'expéditeur ne se change pas dans la signature tapée.
    nameLocked () {
      return !!(this.submitter?.name || '').trim()
    },
    showWriting () {
      return this.writingOpen || !(this.submitter?.name || '').trim()
    },
    stampedText () {
      if (this.stamped?.date && this.stamped?.mention) return 'La date et la mention sont posées pour vous.'
      if (this.stamped?.date) return 'La date est posée pour vous.'
      if (this.stamped?.mention) return 'La mention est posée pour vous.'

      return ''
    },
    sampleText () {
      return this.typedName || this.submitter.name || 'Votre nom'
    },
    submitterSlug () {
      return this.submitter.slug
    },
    format () {
      return this.field.preferences?.format
    },
    // Lizont (#1010) : les façons de signer que CE champ accepte, dans l'ordre du sélecteur.
    modes () {
      const f = this.format
      const list = []

      if (!['typed', 'upload', 'typed_or_upload'].includes(f)) list.push({ key: 'draw', label: 'Dessiner' })
      if (!['drawn', 'upload', 'drawn_or_upload'].includes(f) && (this.withTypedSignature || ['typed', 'typed_or_upload', 'drawn_or_typed'].includes(f))) {
        list.push({ key: 'type', label: 'Taper' })
      }
      if (!['typed', 'drawn', 'drawn_or_typed'].includes(f)) list.push({ key: 'upload', label: 'Importer' })

      return list
    },
    hasSaved () {
      return !!(this.modelValue || this.computedPreviousValue || this.computedPrefillData)
    },
    withSigningReason () {
      return this.requireSigningReason || this.field.preferences?.reasons?.length
    },
    defaultReasons () {
      return {
        [this.t('approved_by')]: this.t('approved'),
        [this.t('reviewed_by')]: this.t('reviewed'),
        [this.t('authored_by')]: this.t('authored_by_me')
      }
    },
    computedPreviousValue () {
      if (this.isUsePreviousValue && this.field.required === true) {
        return this.previousValue
      } else {
        return null
      }
    },
    computedPrefillData () {
      if (this.isUsePreviousValue && this.field.required === true && !this.previousValue && !this.modelValue) {
        return this.prefillData
      } else {
        return null
      }
    },
    previousValueUrl () {
      if (this.computedPrefillData) {
        return this.computedPrefillData.url
      } else {
        return this.attachmentsIndex[this.modelValue || this.computedPreviousValue].url
      }
    }
  },
  created () {
    this.isSignatureStarted = !!(this.computedPreviousValue || this.computedPrefillData)

    if (this.withSigningReason) {
      this.field.preferences ||= {}
      this.field.preferences.reason_field_uuid ||= v4()
      this.isOtherReason = this.reason && !this.defaultReasons[this.reason] &&
        (!this.field.preferences?.reasons?.length || !this.field.preferences.reasons.includes(this.reason))
    }
  },
  async mounted () {
    this.$nextTick(() => this.setCanvasSize())

    if (this.$refs.canvas) {
      // Lizont (#1202) : un trait de stylo (plus fin au départ, plus plein dans la lenteur) à l'encre bleu nuit.
      this.pad = new SignaturePad(this.$refs.canvas, { minWidth: 0.7, maxWidth: 2.6, velocityFilterWeight: 0.6 })
      this.pad.penColor = this.field.preferences?.color || inkColor()

      this.pad.addEventListener('endStroke', () => {
        this.isSignatureStarted = true

        this.$emit('start')
      })

      // #1312 : le trait chaud, la lueur au repos et l'encre qui s'éteint, sur un calque (lizont_charge.js).
      if (this.$refs.heat) {
        this.charge = attachCharge({
          pad: this.pad,
          canvas: this.$refs.canvas,
          heat: this.$refs.heat,
          padEl: this.$refs.padEl,
          charge: this.$refs.charge,
          minLength: 180,
          onTaken: () => this.markChargeReady(),
          onShort: () => this.markChargeReady(),
          onCleared: () => { this.chargeReady = false }
        })
      }

      this.intersectionObserver = new IntersectionObserver((entries) => {
        entries.forEach(entry => {
          if (entry.isIntersecting) {
            this.setCanvasSize()

            if (this.signatureSrc) {
              this.$nextTick(() => this.drawSignatureSrc())
            } else if (this.isTextSignature) {
              this.$nextTick(() => {
                if (this.$refs.textInput && this.field.required === true) {
                  this.initTypedSignature()
                }
              })
            }

            this.intersectionObserver?.disconnect()
          }
        })
      })

      this.intersectionObserver.observe(this.$refs.canvas)

      this.resizeObserver = new ResizeObserver(() => {
        requestAnimationFrame(() => {
          if (!this.$refs.canvas) return
          if (!this.$refs.canvas.parentNode?.clientWidth) return

          const { width, height } = this.$refs.canvas

          this.charge?.cancel(true)
          this.setCanvasSize()

          if (this.$refs.canvas.width !== width || this.$refs.canvas.height !== height) {
            this.redrawCanvas(width, height)
          }
        })
      })

      this.resizeObserver.observe(this.$refs.canvas.parentNode)

      if (this.isTextSignature) {
        this.loadFont()
      }
    }
  },
  beforeUnmount () {
    this.charge?.destroy()
    this.intersectionObserver?.disconnect()
    this.resizeObserver?.disconnect()
    this.stopCheckSignature()
  },
  methods: {
    markChargeReady () {
      if (this.chargeReady) return

      this.chargeReady = true
      this.$emit('charged')
    },
    setMode (key) {
      if (key === this.mode) return

      const wasText = this.isTextSignature

      this.charge?.cancel()
      this.mode = key

      if (key === 'type') {
        loadAllSignatureFonts()
        if (!wasText) this.toggleTextInput()
      } else if (wasText) {
        this.toggleTextInput()
      } else {
        this.remove()
        this.clear()
      }
    },
    clearPad () {
      if (this.mode === 'draw') this.charge?.erase()

      this.clear()

      if (this.mode === 'upload') this.uploadImageInputKey = Math.random().toString()
    },
    lockSwipe () {
      if (this.nativePlatform) {
        window.webkit?.messageHandlers?.native?.postMessage({ type: 'swipe', op: 'lock' })
      }
    },
    unlockSwipe () {
      if (this.nativePlatform) {
        window.webkit?.messageHandlers?.native?.postMessage({ type: 'swipe', op: 'unlock' })
      }
    },
    setCanvasSize () {
      const canvas = this.$refs.canvas

      if (canvas) {
        const width = canvas.parentNode.clientWidth
        const height = Math.round(width / 2.6)

        if (canvas.width !== width * scale || canvas.height !== height * scale) {
          canvas.width = width * scale
          canvas.height = height * scale

          canvas.getContext('2d').scale(scale, scale)
        }
      }
    },
    redrawCanvas (oldWidth, oldHeight) {
      const canvas = this.$refs.canvas

      if (this.pad && !this.isTextSignature && !this.pad.isEmpty() && oldWidth > 0 && oldHeight > 0 && canvas.width > 0 && canvas.height > 0) {
        const sx = canvas.width / oldWidth
        const sy = canvas.height / oldHeight

        const scaledData = this.pad.toData().map((stroke) => ({
          ...stroke,
          points: stroke.points.map((p) => ({ ...p, x: p.x * sx, y: p.y * sy }))
        }))

        this.pad.fromData(scaledData)
      } else if (this.isTextSignature && this.$refs.textInput) {
        this.updateWrittenSignature({ target: this.$refs.textInput })
      }
    },
    remove () {
      this.$emit('update:model-value', '')

      this.isUsePreviousValue = false
      this.isSignatureStarted = false
    },
    loadFont () {
      // L'écriture choisie d'abord (le pavé en a besoin), puis les autres pour les cartes du choix, une fois la page
      // chargée et le navigateur libre (#1316).
      const chosen = loadSignatureFont(this.fontKey)

      chosen.then(() => loadAllSignatureFontsWhenIdle())

      return chosen
    },
    async setFont (key) {
      if (key === this.fontKey) return

      this.fontKey = key
      saveFontKey(key)

      await loadSignatureFont(key)

      if (this.$refs.textInput?.value) {
        this.updateWrittenSignature({ target: this.$refs.textInput })
        inkOnce(this.$refs.padEl)
      }
    },
    showQr () {
      this.isShowQr = true

      this.$nextTick(() => {
        import('qr-creator').then(({ default: Qr }) => {
          if (this.$refs.qrCanvas) {
            Qr.render({
              text: `${document.location.origin}/p/${this.submitterSlug}?f=${this.field.uuid.split('-')[0]}`,
              radius: 0.0,
              ecLevel: 'H',
              background: null,
              size: 132
            }, this.$refs.qrCanvas)
          }
        })
      })

      this.startCheckSignature()
    },
    hideQr () {
      this.isShowQr = false

      this.stopCheckSignature()
    },
    startCheckSignature () {
      const after = JSON.stringify(new Date())

      this.checkSignatureInterval = setInterval(() => {
        this.checkSignature({ after })
      }, 2000)
    },
    stopCheckSignature () {
      if (this.checkSignatureInterval) {
        clearInterval(this.checkSignatureInterval)
      }
    },
    checkSignature (params = {}) {
      return fetch(this.baseUrl + '/s/' + this.submitterSlug + '/values?field_uuid=' + this.field.uuid + '&after=' + params.after, {
        method: 'GET'
      }).then(async (resp) => {
        const { attachment } = await resp.json()

        if (attachment?.uuid) {
          this.$emit('attached', attachment)
          this.$emit('update:model-value', attachment.uuid)
          this.hideQr()
        }
      })
    },
    clear () {
      this.pad.clear()

      this.isSignatureStarted = false

      if (this.$refs.textInput) {
        this.$refs.textInput.value = ''
        // #1202 : le nom effacé doit se voir pour se retaper (un champ caché et vide bloquerait l'envoi sans message).
        this.writingOpen = true
        this.$nextTick(() => this.$refs.textInput?.focus())
      }
    },
    updateWrittenSignature (e) {
      this.isSignatureStarted = !!e.target.value
      this.typedName = e.target.value

      // Lizont (#1202) : l'écriture choisie, posée sur le trait du pavé, à l'encre (lizont_ink.js).
      drawTypedText(this.$refs.canvas, e.target.value, this.fontKey, scale)
    },
    toggleTextInput () {
      this.remove()
      this.clear()
      this.isTextSignature = !this.isTextSignature

      this.$nextTick(() => {
        if (this.isTextSignature) {
          if (this.$refs.textInput) {
            if (this.submitter.name) {
              this.$refs.typeTextButton?.focus()
            } else {
              this.$refs.textInput.focus()
            }

            this.initTypedSignature()

            this.$emit('start')
          }
        } else {
          this.$refs.typeTextButton?.focus()
        }
      })
    },
    async initTypedSignature () {
      if (this.signatureText) {
        this.$refs.textInput.value = this.signatureText
      } else if (this.submitter.name) {
        this.$refs.textInput.value = this.submitter.name
      }

      await this.loadFont()

      if (this.$refs.textInput.value) {
        this.updateWrittenSignature({ target: this.$refs.textInput })
        inkOnce(this.$refs.padEl)
      }
    },
    drawSignatureSrc () {
      const canvas = this.$refs.canvas

      if (!canvas) return

      const img = new Image()

      img.crossOrigin = 'anonymous'

      img.onload = () => {
        const context = canvas.getContext('2d')

        const aspectRatio = img.width / img.height
        const canvasWidth = canvas.width / scale
        const canvasHeight = canvas.height / scale

        let targetWidth = canvasWidth
        let targetHeight = canvasHeight

        if (canvasWidth / canvasHeight > aspectRatio) {
          targetWidth = canvasHeight * aspectRatio
        } else {
          targetHeight = canvasWidth / aspectRatio
        }

        const x = (canvasWidth - targetWidth) / 2
        const y = (canvasHeight - targetHeight) / 2

        context.clearRect(0, 0, canvasWidth, canvasHeight)
        context.drawImage(img, x, y, targetWidth, targetHeight)

        this.isSignatureStarted = true

        this.$emit('start')
      }

      img.onerror = () => {
        console.error(`Failed to load signature image from ${this.signatureSrc}. The remote server must send an Access-Control-Allow-Origin header to allow CORS access.`)
      }

      img.src = this.signatureSrc
    },
    drawImage (event) {
      this.remove()
      this.clear()
      this.isSignatureStarted = true

      this.drawOnCanvas(event.target.files[0], this.$refs.canvas)

      this.uploadImageInputKey = Math.random().toString()
    },
    drawOnCanvas (file, canvas) {
      if (file && file.type.match('image.*')) {
        const reader = new FileReader()

        reader.onload = (event) => {
          const img = new Image()

          img.src = event.target.result

          img.onload = () => {
            const context = canvas.getContext('2d')

            const aspectRatio = img.width / img.height
            const canvasWidth = canvas.width / scale
            const canvasHeight = canvas.height / scale

            let targetWidth = canvasWidth
            let targetHeight = canvasHeight

            if (canvasWidth / canvasHeight > aspectRatio) {
              targetWidth = canvasHeight * aspectRatio
            } else {
              targetHeight = canvasWidth / aspectRatio
            }

            if (targetHeight > targetWidth) {
              const scale = targetHeight / targetWidth
              targetWidth = targetWidth * scale
              targetHeight = targetHeight * scale
            }

            const x = (canvasWidth - targetWidth) / 2
            const y = (canvasHeight - targetHeight) / 2

            setTimeout(() => {
              context.clearRect(0, 0, canvasWidth, canvasHeight)
              context.drawImage(img, x, y, targetWidth, targetHeight)

              this.$emit('start')
            }, 50)
          }
        }

        reader.readAsDataURL(file)
      }
    },
    maybeSetSignedUuid (signedUuid) {
      try {
        if (window.localStorage && signedUuid && this.rememberSignature) {
          const values = window.localStorage.getItem('signed_signature_uuids')

          let data

          if (values) {
            data = JSON.parse(values)
          } else {
            data = {}
          }

          data[this.submitter.email] = signedUuid

          window.localStorage.setItem('signed_signature_uuids', JSON.stringify(data))
        }
      } catch (e) {
        console.error(e)
      }
    },
    submitPrefillAttachment () {
      if (this.dryRun) {
        const attachment = { uuid: Math.random().toString(), url: this.prefillData.url }

        this.$emit('attached', attachment)
        this.$emit('update:model-value', attachment.uuid)

        return Promise.resolve(attachment)
      }

      const formData = new FormData()

      formData.append('prefill_token', this.prefillData.token)

      return fetch(this.baseUrl + `/s/${this.submitterSlug}/prefill_attachments`, {
        method: 'POST',
        headers: { ...this.fetchOptions.headers },
        body: formData
      }).then(async (resp) => {
        if (!resp.ok) {
          const data = await resp.json()

          return Promise.reject(new Error(data.error))
        }

        const attachment = await resp.json()

        this.$emit('attached', attachment)
        this.$emit('update:model-value', attachment.uuid)

        return attachment
      }).catch((error) => {
        this.remove()

        return Promise.reject(error)
      })
    },
    // #1202 : les initiales tirées du nom (« Client Essai » -> « CE »), écrites dans l'écriture choisie, envoyées comme
    // une image d'initiales : le signataire signe une fois, ses cadres d'initiales se remplissent avec la signature.
    async submitInitials () {
      const name = (this.typedName || this.submitter?.name || '').trim()
      const letters = name.split(/[\s-]+/).filter(Boolean).map((w) => w[0]).join('').slice(0, 3).toLocaleUpperCase('fr-FR')

      if (!letters) return null

      await loadSignatureFont(this.fontKey)

      const canvas = document.createElement('canvas')
      const ratio = 3

      canvas.width = 260 * ratio
      canvas.height = 120 * ratio
      canvas.getContext('2d').scale(ratio, ratio)
      drawTypedText(canvas, letters, this.fontKey, ratio, { sizeFactor: 1.15, baseline: 0.66, margin: 16 })

      const blob = await cropCanvasAndExportToPNG(canvas, { errorOnTooSmall: false })
      const file = new File([blob], 'initials.png', { type: 'image/png' })

      if (this.dryRun) {
        const url = await new Promise((resolve) => {
          const reader = new FileReader()

          reader.onloadend = () => resolve(reader.result)
          reader.readAsDataURL(file)
        })
        const attachment = { url, uuid: Math.random().toString() }

        this.$emit('attached', attachment)

        return attachment.uuid
      }

      const formData = new FormData()

      formData.append('file', file)
      formData.append('submitter_slug', this.submitterSlug)
      formData.append('name', 'attachments')
      formData.append('type', 'initials')

      const resp = await fetch(this.baseUrl + `/s/${this.submitterSlug}/upload`, {
        method: 'POST',
        headers: { ...this.fetchOptions.headers },
        body: formData
      })

      if (!resp.ok) return null

      const attachment = await resp.json()

      this.$emit('attached', attachment)

      return attachment.uuid
    },
    openWriting () {
      this.writingOpen = true
      this.$nextTick(() => this.$refs.textInput?.focus())
    },
    async submit () {
      this.lzError = ''

      if (this.computedPrefillData) {
        return this.submitPrefillAttachment()
      }

      if (this.modelValue || this.computedPreviousValue) {
        if (this.computedPreviousValue) {
          this.$emit('update:model-value', this.computedPreviousValue)
        }

        return Promise.resolve({})
      }

      if (this.isSignatureStarted && this.pad.toData().length > 0 && !isValidSignatureCanvas(this.pad.toData())) {
        if (this.field.required === true || this.pad.toData().length > 0) {
          if (isCanvasBlocked()) {
            alert(this.t('browser_privacy_settings_block_canvas'))

            if (window.Rollbar) {
              window.Rollbar.info('Canvas blocked')
            }
          } else {
            alert(this.t('signature_is_too_small_or_simple_please_redraw'))
          }

          return Promise.reject(new Error('Image too small or simple'))
        } else {
          Promise.resolve({})
        }
      }

      return new Promise((resolve, reject) => {
        cropCanvasAndExportToPNG(this.$refs.canvas, { errorOnTooSmall: true }).then(async (blob) => {
          const file = new File([blob], 'signature.png', { type: 'image/png' })

          if (this.dryRun) {
            const reader = new FileReader()

            reader.readAsDataURL(file)

            reader.onloadend = () => {
              const attachment = { url: reader.result, uuid: Math.random().toString() }

              this.$emit('attached', attachment)
              this.$emit('update:model-value', attachment.uuid)

              resolve(attachment)
            }
          } else {
            const formData = new FormData()

            formData.append('file', file)
            formData.append('submitter_slug', this.submitterSlug)
            formData.append('name', 'attachments')
            formData.append('remember_signature', this.rememberSignature)
            formData.append('type', 'signature')

            return fetch(this.baseUrl + `/s/${this.submitterSlug}/upload`, {
              method: 'POST',
              headers: { ...this.fetchOptions.headers },
              body: formData
            }).then((resp) => {
              if (resp.status === 404) {
                return fetch(this.baseUrl + '/api/attachments', {
                  method: 'POST',
                  headers: { ...this.fetchOptions.headers },
                  body: formData
                })
              } else {
                return resp
              }
            }).then(async (resp) => {
              if (resp.status === 422 || resp.status === 500) {
                const data = await resp.json()

                return Promise.reject(new Error(data.error))
              }

              const attachment = await resp.json()

              this.$emit('attached', attachment)
              this.$emit('update:model-value', attachment.uuid)

              this.maybeSetSignedUuid(attachment.signed_uuid)

              return resolve(attachment)
            })
          }
        }).catch((error) => {
          if (this.field.required === true) {
            if (isCanvasBlocked()) {
              alert(this.t('browser_privacy_settings_block_canvas'))

              if (window.Rollbar) {
                window.Rollbar.info('Canvas blocked')
              }
            } else {
              alert(this.t('signature_is_too_small_or_simple_please_redraw'))
            }

            return reject(error)
          } else {
            return resolve({})
          }
        })
      })
    }
  }
}
</script>
