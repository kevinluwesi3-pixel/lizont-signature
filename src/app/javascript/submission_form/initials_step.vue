<template>
  <!-- Lizont (#1202) : la fenêtre des initiales sur le modèle de celle de la signature (signature_step.vue) : mêmes
       façons de faire en sélecteur segmenté (Dessiner, Taper, Importer), même pavé, même encre, et l'écriture choisie
       pour la signature (lizont_ink.js). Le moteur ne change pas : même canevas, même envoi (submit, inchangé). -->
  <div
    dir="auto"
    class="lz-sign lz-initials"
  >
    <header class="lz-sign-head">
      <h2 class="lz-sign-title">
        Vos initiales
      </h2>
      <p class="lz-sign-sub">
        Elles apparaîtront sur le document, à l'endroit prévu.
      </p>
    </header>
    <div
      v-if="field.description"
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
    <div
      v-if="!hasSaved"
      class="lz-segmented"
      role="tablist"
      aria-label="Façon de parapher"
      :style="{ '--lz-seg-count': 3, '--lz-seg-index': modeIndex }"
    >
      <span
        class="lz-segmented-thumb"
        aria-hidden="true"
      />
      <button
        type="button"
        role="tab"
        class="lz-segmented-item"
        :class="{ 'is-active': mode === 'draw' }"
        :aria-selected="mode === 'draw' ? 'true' : 'false'"
        @click="setMode('draw')"
      >
        Dessiner
      </button>
      <button
        id="type_text_button"
        type="button"
        role="tab"
        class="lz-segmented-item"
        :class="{ 'is-active': mode === 'type' }"
        :aria-selected="mode === 'type' ? 'true' : 'false'"
        @click="setMode('type')"
      >
        Taper
      </button>
      <button
        type="button"
        role="tab"
        class="lz-segmented-item upload-image-button"
        :class="{ 'is-active': mode === 'upload' }"
        :aria-selected="mode === 'upload' ? 'true' : 'false'"
        @click="setMode('upload')"
      >
        Importer
      </button>
    </div>
    <div
      ref="padEl"
      class="lz-pad lz-pad-initials select-none"
      :class="{ 'is-saved': hasSaved, 'is-typed': !isDrawInitials, 'is-drawing': !hasSaved && mode === 'draw' }"
    >
      <img
        v-if="hasSaved"
        :src="previousValueUrl"
        :alt="field.name || 'Initiales'"
        class="lz-pad-image"
      >
      <canvas
        v-show="!hasSaved"
        ref="canvas"
        role="img"
        :aria-label="mode === 'draw' ? 'Zone où dessiner vos initiales' : 'Aperçu de vos initiales'"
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
        v-if="!hasSaved && (!isDrawInitials || mode === 'upload')"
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
        v-if="!hasSaved && mode === 'draw' && !isInitialsStarted"
        class="lz-pad-hint"
        aria-hidden="true"
      >
        Dessinez vos initiales ici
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
        Initiales prises
      </p>
      <div
        v-if="!hasSaved && mode === 'upload' && !isInitialsStarted"
        class="lz-pad-upload"
      >
        <button
          type="button"
          class="lz-btn lz-btn-secondary"
          @click="$refs.uploadInput.click()"
        >
          Choisir une image
        </button>
        <span class="lz-pad-upload-note">PNG ou JPEG, sur fond clair</span>
      </div>
      <button
        v-if="!hasSaved && isInitialsStarted"
        type="button"
        class="lz-pad-clear clear-canvas-button"
        @click="clearPad"
      >
        Effacer
      </button>
    </div>
    <input
      :key="uploadImageInputKey"
      ref="uploadInput"
      type="file"
      hidden
      accept="image/*"
      @change="drawImage"
    >
    <div
      v-if="hasSaved"
      class="lz-pad-foot"
    >
      <span>Initiales enregistrées</span>
      <button
        type="button"
        class="lz-link"
        @click="remove"
      >
        Refaire mes initiales
      </button>
    </div>
    <div
      v-if="!isDrawInitials && !hasSaved"
      class="lz-field"
    >
      <label
        for="initials_text_input"
        class="lz-field-label"
      >Vos initiales</label>
      <input
        id="initials_text_input"
        ref="textInput"
        class="lz-input"
        :required="field.required && !isInitialsStarted"
        :placeholder="field.required ? 'Par exemple : KL' : 'Par exemple : KL (facultatif)'"
        type="text"
        maxlength="6"
        autocomplete="off"
        @focus="$emit('focus')"
        @input="updateWrittenInitials"
      >
    </div>
  </div>
</template>

<script>
import { cropCanvasAndExportToPNG } from './crop_canvas'
import { isCanvasBlocked } from './validate_signature'
import SignaturePad from 'signature_pad'
import AppearsOn from './appears_on'
import MarkdownContent from './markdown_content'
import SignatureStep from './signature_step'
import { attachCharge } from './lizont_charge'
import { storedFontKey, loadSignatureFont, drawTypedText, inkColor, inkOnce } from './lizont_ink'

const scale = 3

export default {
  name: 'InitialsStep',
  components: {
    AppearsOn,
    MarkdownContent
  },
  inject: ['baseUrl', 'fetchOptions', 't'],
  props: {
    field: {
      type: Object,
      required: true
    },
    submitter: {
      type: Object,
      required: true
    },
    dryRun: {
      type: Boolean,
      required: false,
      default: false
    },
    submitterSlug: {
      type: String,
      required: true
    },
    showFieldNames: {
      type: Boolean,
      required: false,
      default: true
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
  emits: ['attached', 'update:model-value', 'start', 'minimize', 'focus'],
  data () {
    return {
      isInitialsStarted: false,
      isUsePreviousValue: true,
      isDrawInitials: false,
      uploadImageInputKey: Math.random().toString(),
      mode: 'type',
      fontKey: storedFontKey()
    }
  },
  computed: {
    hasSaved () {
      return !!(this.modelValue || this.computedPreviousValue || this.computedPrefillData)
    },
    modeIndex () {
      return ['draw', 'type', 'upload'].indexOf(this.mode)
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
    this.isInitialsStarted = !!(this.computedPreviousValue || this.computedPrefillData)
  },
  async mounted () {
    this.$nextTick(() => {
      if (this.$refs.canvas) {
        this.$refs.canvas.width = this.$refs.canvas.parentNode.clientWidth * scale
        this.$refs.canvas.height = (this.$refs.canvas.parentNode.clientWidth / 4.5) * scale

        this.$refs.canvas.getContext('2d').scale(scale, scale)
      }
    })

    if (this.$refs.canvas) {
      this.pad = new SignaturePad(this.$refs.canvas, { minWidth: 0.7, maxWidth: 2.6, velocityFilterWeight: 0.6 })
      this.pad.penColor = this.field.preferences?.color || inkColor()

      this.pad.addEventListener('beginStroke', () => {
        this.isInitialsStarted = true

        this.$emit('start')
      })

      // #1312 : le même calque que la signature (lizont_charge.js) ; des initiales sont courtes, la lueur vient plus tôt.
      if (this.$refs.heat) {
        this.charge = attachCharge({ pad: this.pad, canvas: this.$refs.canvas, heat: this.$refs.heat, padEl: this.$refs.padEl, charge: this.$refs.charge, minLength: 70 })
      }

      this.intersectionObserver = new IntersectionObserver((entries, observer) => {
        entries.forEach(entry => {
          if (entry.isIntersecting) {
            this.$refs.canvas.width = this.$refs.canvas.parentNode.clientWidth * scale
            this.$refs.canvas.height = (this.$refs.canvas.parentNode.clientWidth / 4.5) * scale

            this.$refs.canvas.getContext('2d').scale(scale, scale)

            if (!this.isDrawInitials) {
              this.$nextTick(() => {
                if (this.$refs.textInput && this.field.required === true) {
                  this.initTextInitial()
                }
              })
            }

            this.intersectionObserver?.disconnect()
          }
        })
      })

      this.intersectionObserver.observe(this.$refs.canvas)
    }
  },
  beforeUnmount () {
    this.charge?.destroy()
    this.intersectionObserver?.disconnect()
  },
  methods: {
    lockSwipe: SignatureStep.methods.lockSwipe,
    unlockSwipe: SignatureStep.methods.unlockSwipe,
    drawOnCanvas: SignatureStep.methods.drawOnCanvas,
    setMode (key) {
      if (key === this.mode) return

      const wantsText = key === 'type'

      this.charge?.cancel()
      this.mode = key

      if (wantsText === this.isDrawInitials) {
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
    drawImage (event) {
      this.remove()
      this.isInitialsStarted = true

      this.drawOnCanvas(event.target.files[0], this.$refs.canvas)

      this.uploadImageInputKey = Math.random().toString()
    },
    remove () {
      this.$emit('update:model-value', '')

      this.isUsePreviousValue = false
      this.isInitialsStarted = false
    },
    clear () {
      this.pad.clear()

      this.isInitialsStarted = false

      if (this.$refs.textInput) {
        this.$refs.textInput.value = ''
      }
    },
    updateWrittenInitials (e) {
      this.isInitialsStarted = !!e.target.value

      // Lizont (#1202) : l'écriture de la signature, plus grande (deux ou trois lettres), à l'encre.
      drawTypedText(this.$refs.canvas, e.target.value, this.fontKey, scale, { sizeFactor: 1.05, baseline: 0.68 })
    },
    toggleTextInput () {
      this.remove()
      this.clear()
      this.isDrawInitials = !this.isDrawInitials

      if (!this.isDrawInitials) {
        this.$nextTick(() => {
          if (this.$refs.textInput) {
            if (!this.submitter.name) {
              this.$refs.textInput.focus()
            }

            this.initTextInitial()

            this.$emit('start')
          }
        })
      }
    },
    async initTextInitial () {
      await loadSignatureFont(this.fontKey)

      if (!this.$refs.textInput) return

      if (this.submitter.name && !this.$refs.textInput.value) {
        const parts = this.submitter.name.trim().split(/\s+/)

        this.$refs.textInput.value = (parts.length > 1 ? [parts[0], parts[parts.length - 1]] : parts).map((part) => part[0]?.toUpperCase() || '').join('')
      }

      if (this.$refs.textInput.value) {
        this.updateWrittenInitials({ target: this.$refs.textInput })
        inkOnce(this.$refs.padEl)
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
    async submit () {
      if (this.computedPrefillData) {
        return this.submitPrefillAttachment()
      }

      if (this.modelValue || this.computedPreviousValue) {
        if (this.computedPreviousValue) {
          this.$emit('update:model-value', this.computedPreviousValue)
        }

        return Promise.resolve({})
      }

      return new Promise((resolve, reject) => {
        cropCanvasAndExportToPNG(this.$refs.canvas, { errorOnTooSmall: true }).then(async (blob) => {
          const file = new File([blob], 'initials.png', { type: 'image/png' })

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
            formData.append('type', 'initials')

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
