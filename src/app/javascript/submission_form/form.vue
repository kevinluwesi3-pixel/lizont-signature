<template>
  <Teleport
    v-if="withAccessibilityAreas === null && !isAccessibilityMode"
    to="#sr_only_content"
  >
    <button
      class="sr-only focus:not-sr-only focus:absolute focus:top-2 focus:left-2 focus:z-[100] focus:px-4 focus:py-2 focus:bg-base-100 focus:text-base-content focus:rounded focus:shadow-lg"
      @click="isAccessibilityMode = true"
    >
      {{ t('enter_screen_reader_mode') }}
    </button>
  </Teleport>
  <Teleport
    v-for="item in (withAccessibilityAreas === null ? schema : [])"
    :key="item.attachment_uuid"
    :to="`#document-${item.attachment_uuid} .sr_only_content`"
  >
    <button
      v-if="!isAccessibilityMode"
      class="sr-only focus:not-sr-only focus:absolute focus:top-2 focus:left-2 focus:z-[100] focus:px-4 focus:py-2 focus:bg-base-100 focus:text-base-content focus:rounded focus:shadow-lg"
      @click="isAccessibilityMode = true"
    >
      {{ t('enter_screen_reader_mode') }}
    </button>
  </Teleport>
  <AccessibilityAreas
    v-if="withAccessibilityAreas || isAccessibilityMode"
    ref="areas"
    :load-text-runs="loadTextRuns"
    :steps="stepFields"
    :readonly-conditional-fields="readonlyConditionalFields"
    :readonly-conditional-field-values="readonlyConditionalFieldValues"
    :formula-fields="formulaFields"
    :fields-uuid-index="fieldsUuidIndex"
    :values="values"
    :readonly-values="readonlyFieldValues"
    :submitter="submitter"
    :scroll-el="scrollEl"
    :current-step="currentStepFields"
    :with-field-placeholder="withFieldPlaceholder"
    :with-signature-id="withSignatureId"
    :with-label="withFieldLabels && !isAnonymousChecboxes && showFieldNames"
    :scroll-padding="scrollPadding"
    :attachments-index="attachmentsIndex"
    :filled-fields-index="filledFieldsIndex"
    @focus-step="[saveStep(), currentField.type !== 'checkbox' ? isFormVisible = true : '', goToStep($event, false, true)]"
  />
  <FieldAreas
    v-if="!withAccessibilityAreas && !isAccessibilityMode"
    ref="areas"
    :steps="stepFields"
    :values="values"
    :with-field-placeholder="withFieldPlaceholder"
    :submitter="submitter"
    :scroll-el="scrollEl"
    :with-signature-id="withSignatureId"
    :attachments-index="attachmentsIndex"
    :with-label="withFieldLabels && !isAnonymousChecboxes && showFieldNames"
    :current-step="currentStepFields"
    :scroll-padding="scrollPadding"
    @focus-step="[saveStep(), currentField.type !== 'checkbox' ? isFormVisible = true : '', goToStep($event, false, true)]"
  />
  <FieldAreas
    v-if="!withAccessibilityAreas && !isAccessibilityMode"
    :steps="readonlyConditionalFields.map((e) => [e])"
    :values="readonlyConditionalFieldValues"
    :submitter="submitter"
    :attachments-index="attachmentsIndex"
    :submittable="false"
  />
  <FormulaFieldAreas
    v-if="!withAccessibilityAreas && !isAccessibilityMode && formulaFields.length"
    :fields="formulaFields"
    :fields-uuid-index="fieldsUuidIndex"
    :readonly-values="readonlyFieldValues"
    :values="values"
  />
  <Teleport
    v-if="completeButtonToRef"
    :to="completeButtonToRef"
  >
    <span
      v-if="(emptyValueRequiredStep && ((stepFields.length - 1) !== currentStep || currentStepFields !== emptyValueRequiredStep)) || isCompleted"
      class="tooltip-left"
      :class="{ tooltip: !isCompleted }"
      :data-tip="t('fill_all_required_fields_to_complete')"
    >
      <button
        class="btn btn-sm btn-neutral text-white px-4 w-full flex justify-center btn-disabled pointer-events-auto"
        @click="[isFormVisible = true, !isCompleted && goToStep(stepFields.indexOf(emptyValueRequiredStep), true, false)]"
      >
        {{ t('complete') }}
      </button>
    </span>
    <button
      v-else
      id="complete_form_button"
      class="btn btn-sm btn-neutral text-white px-4 w-full flex justify-center"
      form="complete_form"
      type="submit"
      name="completed"
      value="true"
      :disabled="isSubmittingComplete"
    >
      <span class="flex items-center">
        <IconInnerShadowTop
          v-if="isSubmittingComplete"
          class="mr-1 animate-spin w-5 h-5"
          aria-hidden="true"
        />
        <span>
          {{ t('complete') }}
        </span>
      </span>
    </button>
  </Teleport>
  <Teleport
    v-for="ref in (showCompleteButton ? [completeButtonContainer, completeButtonScrollContainer].filter(Boolean) : [])"
    :key="ref"
    :to="ref"
  >
    <button
      class="complete-button btn btn-sm btn-neutral text-white px-4"
      form="complete_form"
      type="submit"
      name="completed"
      value="true"
      :disabled="isSubmittingComplete"
    >
      <span class="flex items-center">
        <IconInnerShadowTop
          v-if="isSubmittingComplete"
          class="mr-1 animate-spin w-5 h-5"
          aria-hidden="true"
        />
        <span>
          {{ t('complete') }}
        </span>
      </span>
    </button>
  </Teleport>
  <Teleport
    v-if="isSearchOpen"
    :to="searchContainer"
  >
    <Search
      ref="search"
      v-model="searchQuery"
      :load-text-runs="loadTextRuns"
      @close="isSearchOpen = false"
    />
  </Teleport>
  <form
    v-if="!isCompleted && !isInvite"
    id="complete_form"
    class="hidden"
    :action="submitPath"
    method="post"
    @submit.prevent="submitStep"
  />
  <!-- Lizont (#1010) : l'action du parcours vit dans la barre du bas de la page (#lz_cta), à côté du compte des
       champs ; sans cette barre (aperçu de l'administrateur), elle reste ici. Mots de Lizont, en français. -->
  <Teleport
    to="#lz_cta"
    :disabled="!hasLizontBar"
  >
    <button
      v-if="!isFormVisible && currentField && !isCompleted"
      id="expand_form_button"
      type="button"
      class="lz-btn lz-btn-primary"
      :class="{ 'lz-btn-reading': lizontGate }"
      @click.prevent="lizontGate ? lizontReadOn() : openFromBar()"
    >
      <template v-if="['initials', 'signature'].includes(currentField.type) && lizontGate">
        Continuer<span class="lz-wide-only"> la lecture</span>
        <svg
          class="lz-btn-icon"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          stroke-width="2"
          stroke-linecap="round"
          stroke-linejoin="round"
          aria-hidden="true"
        ><path d="M12 5v14" /><path d="m19 12-7 7-7-7" /></svg>
      </template>
      <template v-else-if="['initials', 'signature'].includes(currentField.type)">
        Signer
      </template>
      <template v-else-if="isShowContinue || alwaysMinimize">
        Continuer
      </template>
      <template v-else>
        Commencer
      </template>
    </button>
  </Teleport>
  <div
    v-if="currentField && isFormVisible && isSignatureSheet && !isCompleted"
    class="lz-scrim"
    aria-hidden="true"
    @click="minimizeForm"
  />
  <div
    v-if="currentField"
    v-show="isFormVisible"
    id="form_container"
    class="form-container lz-sheet"
    :class="isSignatureSheet ? 'lz-sheet-dialog' : 'lz-sheet-dock'"
    :role="isSignatureSheet ? 'dialog' : 'region'"
    :aria-modal="isSignatureSheet ? 'true' : undefined"
    :aria-label="isSignatureSheet ? 'Votre signature' : 'Champ à compléter'"
  >
    <button
      v-if="!isCompleted"
      id="minimize_form_button"
      type="button"
      class="lz-close minimize-form-button"
      title="Fermer"
      aria-label="Fermer"
      @click.prevent="minimizeForm"
    >
      <IconX
        :width="18"
        :height="18"
        stroke-width="1.75"
        aria-hidden="true"
      />
    </button>
    <div class="lz-sheet-body">
      <form
        v-if="!isCompleted && !isInvite"
        id="steps_form"
        ref="form"
        :action="submitPath"
        method="post"
        class="steps-form"
        @submit.prevent="submitStep"
      >
        <input
          type="hidden"
          name="authenticity_token"
          :value="authenticityToken"
        >
        <input
          value="put"
          name="_method"
          type="hidden"
        >
        <input
          v-if="validate === false"
          value="false"
          name="validate"
          type="hidden"
        >
        <div>
          <div v-if="['cells', 'text'].includes(currentField.type)">
            <TextStep
              :key="currentField.uuid"
              v-model="values[currentField.uuid]"
              :show-field-names="showFieldNames"
              :field="currentField"
              @focus="scrollIntoField(currentField)"
            />
          </div>
          <NumberStep
            v-else-if="currentField.type === 'number'"
            :key="currentField.uuid"
            v-model="values[currentField.uuid]"
            :show-field-names="showFieldNames"
            :field="currentField"
            @focus="scrollIntoField(currentField)"
          />
          <DateStep
            v-else-if="currentField.type === 'date'"
            :key="currentField.uuid"
            v-model="values[currentField.uuid]"
            :show-field-names="showFieldNames"
            :field="currentField"
            @submit="!isSubmitting && submitStep()"
            @focus="scrollIntoField(currentField)"
          />
          <div v-else-if="currentField.type === 'select'">
            <label
              v-if="showFieldNames && (currentField.name || currentField.title)"
              :for="currentField.uuid"
              dir="auto"
              class="label text-xl sm:text-2xl py-0 mb-2 sm:mb-3.5 field-name-label"
              :class="{ 'mb-2': !currentField.description }"
            >
              <MarkdownContent
                v-if="currentField.title"
                :string="currentField.title"
              />
              <template v-else>
                {{ currentField.name }}
              </template>
              <template v-if="!currentField.required">
                <span :class="{ 'hidden sm:inline': (currentField.title || currentField.name).length > 20 }">
                  ({{ t('optional') }})
                </span>
              </template>
            </label>
            <div
              v-else
              class="py-1"
            />
            <div
              v-if="currentField.description"
              :id="currentField.uuid + '-desc'"
              dir="auto"
              class="mb-3 px-1 field-description-text"
            >
              <MarkdownContent :string="currentField.description" />
            </div>
            <AppearsOn :field="currentField" />
            <select
              :id="currentField.uuid"
              dir="auto"
              :required="currentField.required"
              :aria-label="showFieldNames && (currentField.name || currentField.title) ? undefined : (currentField.name || currentField.title || t('select_your_option'))"
              :aria-describedby="currentField.description ? currentField.uuid + '-desc' : undefined"
              class="select base-input !text-2xl w-full text-center font-normal"
              :class="{ 'text-gray-300': !values[currentField.uuid] }"
              :name="`values[${currentField.uuid}]`"
              @change="values[currentField.uuid] = $event.target.value"
              @focus="scrollIntoField(currentField)"
            >
              <option
                value=""
                :selected="!values[currentField.uuid]"
                class="text-gray-300"
              >
                {{ t('select_your_option') }}
              </option>
              <option
                v-for="option in currentField.options"
                :key="option.uuid"
                :selected="values[currentField.uuid] == option.value"
                :value="option.value"
                class="text-base-content"
              >
                {{ option.value }}
              </option>
            </select>
          </div>
          <div v-else-if="currentField.type === 'radio'">
            <label
              v-if="showFieldNames && (currentField.name || currentField.title)"
              :id="currentField.uuid + '-radio-label'"
              dir="auto"
              class="label text-xl sm:text-2xl py-0 mb-2 sm:mb-3.5 field-name-label"
              :class="{ 'mb-2': !currentField.description }"
            >
              <MarkdownContent
                v-if="currentField.title"
                :string="currentField.title"
              />
              <template v-else>
                {{ currentField.name }}
              </template>
              <template v-if="!currentField.required">
                <span :class="{ 'hidden sm:inline': (currentField.title || currentField.name).length > 20 }">
                  ({{ t('optional') }})
                </span>
              </template>
            </label>
            <div
              v-if="currentField.description"
              :id="currentField.uuid + '-desc'"
              dir="auto"
              class="mb-3 px-1 field-description-text"
            >
              <MarkdownContent :string="currentField.description" />
            </div>
            <div class="flex w-full max-h-44 overflow-y-auto">
              <div
                v-if="!showFieldNames || (currentField.options.every((e) => !e.value) && currentField.options.length > 4)"
                class="text-xl px-1"
              >
                <span
                  @click="scrollIntoField(currentField)"
                >
                  {{ t('complete_hightlighted_checkboxes_and_click') }} <span class="font-semibold">{{ submitButtonText }}</span>.
                </span>
              </div>
              <div
                class="space-y-3.5 mx-auto"
                role="radiogroup"
                :aria-labelledby="(currentField.name || currentField.title) ? currentField.uuid + '-radio-label' : null"
                :class="{ hidden: !showFieldNames || (currentField.options.every((e) => !e.value) && currentField.options.length > 4) }"
              >
                <div
                  v-for="(option, index) in currentField.options"
                  :key="option.uuid"
                >
                  <label
                    :for="option.uuid"
                    class="flex items-center space-x-3 radio-label"
                  >
                    <input
                      :id="option.uuid"
                      v-model="values[currentField.uuid]"
                      type="radio"
                      class="base-radio !h-7 !w-7"
                      :name="`values[${currentField.uuid}]`"
                      :value="option.value || `${t('option')} ${index + 1}`"
                      :required="currentField.required"
                      @click="scrollIntoField(currentField)"
                    >
                    <span class="text-xl">
                      {{ option.value || `${t('option')} ${index + 1}` }}
                    </span>
                  </label>
                </div>
              </div>
            </div>
          </div>
          <MultiSelectStep
            v-else-if="currentField.type === 'multiple'"
            :key="currentField.uuid"
            v-model="values[currentField.uuid]"
            :show-field-names="showFieldNames"
            :is-last-step="stepFields.length === currentStep + 1"
            :field="currentField"
          />
          <div
            v-else-if="currentField.type === 'checkbox'"
          >
            <div
              v-if="currentField.description"
              :id="currentField.uuid + '-desc'"
              dir="auto"
              class="mb-3 px-1 field-description-text"
            >
              <MarkdownContent :string="currentField.description" />
            </div>
            <div
              class="flex w-full max-h-44 overflow-y-auto"
            >
              <input
                type="hidden"
                name="cast_boolean"
                value="true"
              >
              <div
                class="space-y-3.5 mx-auto"
              >
                <template v-if="isAnonymousChecboxes || !showFieldNames">
                  <span class="text-xl">
                    {{ t('complete_hightlighted_checkboxes_and_click') }} <span class="font-semibold">{{ submitButtonText }}</span>.
                  </span>
                  <input
                    v-for="field in currentStepFields"
                    :key="field.uuid"
                    type="hidden"
                    :name="`values[${field.uuid}]`"
                    :value="!!values[field.uuid]"
                  >
                </template>
                <template v-else>
                  <div
                    v-for="(field, index) in currentStepFields"
                    :key="field.uuid"
                  >
                    <label
                      :for="field.uuid"
                      class="flex items-center space-x-3 checkbox-label"
                    >
                      <input
                        type="hidden"
                        :name="`values[${field.uuid}]`"
                        :value="!!values[field.uuid]"
                      >
                      <input
                        :id="field.uuid"
                        type="checkbox"
                        class="base-checkbox !h-7 !w-7"
                        :required="field.required"
                        :checked="!!values[field.uuid]"
                        @click="[scrollIntoField(field), values[field.uuid] = !values[field.uuid]]"
                      >
                      <span
                        v-if="field.title"
                        class="text-xl"
                      >
                        <MarkdownContent :string="field.title" />
                      </span>
                      <span
                        v-else
                        class="text-xl"
                      >
                        {{ field.name || field.type + ' ' + (index + 1) }}
                      </span>
                    </label>
                  </div>
                </template>
              </div>
            </div>
          </div>
          <ImageStep
            v-else-if="currentField.type === 'image' || currentField.type === 'stamp'"
            :key="currentField.uuid"
            v-model="values[currentField.uuid]"
            :field="currentField"
            :dry-run="dryRun"
            :attachments-index="attachmentsIndex"
            :submitter-slug="submitterSlug"
            :show-field-names="showFieldNames"
            @attached="[attachments.push($event), scrollIntoField(currentField)]"
          />
          <SignatureStep
            v-else-if="currentField.type === 'signature'"
            ref="currentStep"
            :key="currentField.uuid"
            v-model="values[currentField.uuid]"
            :reason="values[currentField.preferences?.reason_field_uuid]"
            :field="currentField"
            :sign-group="currentStepFields"
            :stamped="lizontStamped"
            :values="values"
            :previous-value="previousSignatureValueFor(currentField)"
            :prefill-data="prefillSignature"
            :with-typed-signature="withTypedSignature"
            :remember-signature="rememberSignature"
            :attachments-index="attachmentsIndex"
            :require-signing-reason="requireSigningReason"
            :signature-text="signatureText"
            :signature-src="signatureSrc"
            :button-text="submitButtonText"
            :dry-run="dryRun"
            :with-disclosure="withDisclosure"
            :with-qr-button="withQrButton"
            :submitter="submitter"
            :show-field-names="showFieldNames"
            :native-platform="nativePlatform"
            @update:reason="values[currentField.preferences?.reason_field_uuid] = $event"
            @attached="attachments.push($event)"
            @start="scrollIntoField(currentField)"
            @charged="wakeSubmitButton"
            @minimize="minimizeForm"
          />
          <InitialsStep
            v-else-if="currentField.type === 'initials'"
            ref="currentStep"
            :key="currentField.uuid"
            v-model="values[currentField.uuid]"
            :field="currentField"
            :dry-run="dryRun"
            :submitter="submitter"
            :previous-value="previousInitialsValue"
            :prefill-data="prefillInitials"
            :attachments-index="attachmentsIndex"
            :show-field-names="showFieldNames"
            :submitter-slug="submitterSlug"
            :native-platform="nativePlatform"
            @attached="attachments.push($event)"
            @start="scrollIntoField(currentField)"
            @focus="scrollIntoField(currentField)"
            @minimize="minimizeForm"
          />
          <AttachmentStep
            v-else-if="currentField.type === 'file'"
            :key="currentField.uuid"
            v-model="values[currentField.uuid]"
            :dry-run="dryRun"
            :field="currentField"
            :attachments-index="attachmentsIndex"
            :submitter-slug="submitterSlug"
            @attached="[attachments.push($event), scrollIntoField(currentField)]"
          />
          <PhoneStep
            v-else-if="currentField.type === 'phone'"
            ref="currentStep"
            :key="currentField.uuid"
            v-model="values[currentField.uuid]"
            :field="currentField"
            :locale="language?.toLowerCase() || browserLanguage"
            :show-field-names="showFieldNames"
            :verified-value="phoneVerifiedValues[currentField.uuid]"
            :default-value="submitter.phone"
            :submitter-slug="submitterSlug"
            @focus="scrollIntoField(currentField)"
            @submit="!isSubmitting && submitStep()"
          />
          <PaymentStep
            v-else-if="currentField.type === 'payment'"
            ref="currentStep"
            :key="currentField.uuid"
            v-model="values[currentField.uuid]"
            :field="currentField"
            :submitter-slug="submitterSlug"
            :fields="formulaFields"
            :fields-uuid-index="fieldsUuidIndex"
            :values="values"
            :readonly-values="readonlyFieldValues"
            :fetch-options="fetchOptions"
            :provider="paymentProvider"
            @attached="attachments.push($event)"
            @focus="scrollIntoField(currentField)"
            @submit="!isSubmitting && submitStep()"
          />
          <KbaStep
            v-else-if="currentField.type === 'kba'"
            ref="currentStep"
            :key="currentField.uuid"
            :submitter="submitter"
            :empty-value-required-step="emptyValueRequiredStep"
            :field="currentField"
            :submitter-slug="submitterSlug"
            :fetch-options="fetchOptions"
            :values="values"
            @submit="!isSubmitting && submitStep()"
          />
          <VerificationStep
            v-else-if="currentField.type === 'verification'"
            ref="currentStep"
            :key="currentField.uuid"
            :locale="language?.toLowerCase() || browserLanguage"
            :submitter="submitter"
            :empty-value-required-step="emptyValueRequiredStep"
            :field="currentField"
            :submitter-slug="submitterSlug"
            :fetch-options="fetchOptions"
            :values="values"
            @focus="scrollIntoField(currentField)"
            @submit="!isSubmitting && submitStep()"
          />
        </div>
        <div
          v-if="(currentField.type !== 'payment' && currentField.type !== 'verification' && currentField.type !== 'kba') || submittedValues[currentField.uuid]"
          class="lz-sheet-actions"
        >
          <!-- #1312 : sur la fenêtre de signature, on reste appuyé jusqu'à ce que le bouton soit plein (lizont_maintien.js). -->
          <button
            id="submit_form_button"
            ref="submitButton"
            v-lz-hold="isSignatureSheet"
            type="submit"
            class="lz-btn lz-btn-primary lz-btn-block submit-form-button"
            :disabled="isButtonDisabled"
            :aria-describedby="isSignatureSheet ? 'lz_hold_hint' : undefined"
          >
            <IconInnerShadowTop
              v-if="isSubmitting"
              class="lz-spin"
              :width="18"
              :height="18"
              aria-hidden="true"
            />
            <span>{{ isSubmitting ? 'Un instant…' : lizontSubmitText }}</span>
          </button>
          <p
            v-if="isSignatureSheet"
            id="lz_hold_hint"
            class="lz-hold-hint"
            aria-live="polite"
          >
            {{ lzHoldHint }}
          </p>
          <div
            v-if="showFillAllRequiredFields"
            role="alert"
            class="lz-sheet-alert"
          >
            {{ t('please_fill_all_required_fields') }}
          </div>
        </div>
      </form>
      <InviteForm
        v-else-if="isInvite"
        :submitters="inviteSubmitters"
        :optional-submitters="optionalInviteSubmitters"
        :fetch-options="fetchOptions"
        :submitter-slug="submitterSlug"
        :authenticity-token="authenticityToken"
        :url="baseUrl + submitPath + '/invite'"
        :style="{ maxWidth: isBreakpointMd ? '582px' : '' }"
        @success="[isInvite = false, performComplete($event)]"
      />
      <FormCompleted
        v-else
        :is-demo="isDemo"
        :attribution="attribution"
        :has-signature-fields="stepFields.some((fields) => fields.some((f) => ['signature', 'initials'].includes(f.type)))"
        :has-multiple-documents="hasMultipleDocuments"
        :completed-button="completedRedirectUrl ? {} : completedButton"
        :fetch-options="fetchOptions"
        :completed-message="completedRedirectUrl ? {} : completedMessage"
        :with-send-copy-button="withSendCopyButton && !completedRedirectUrl"
        :with-download-button="withDownloadButton && !completedRedirectUrl && !dryRun"
        :with-confetti="withConfetti"
        :can-send-email="canSendEmail && !!submitter.email"
        :submitter-slug="submitterSlug"
        :native-platform="nativePlatform"
      />
    </div>
  </div>
</template>

<script>
import FieldAreas from './areas'
import FormulaFieldAreas from './formula_areas'
import AccessibilityAreas from './accessibility_areas'
import Search from './search'
import ImageStep from './image_step'
import SignatureStep from './signature_step'
import InitialsStep from './initials_step'
import AttachmentStep from './attachment_step'
import MultiSelectStep from './multi_select_step'
import PhoneStep from './phone_step'
import PaymentStep from './payment_step'
import VerificationStep from './verification_step'
import KbaStep from './kba_step'
import TextStep from './text_step'
import NumberStep from './number_step'
import DateStep from './date_step'
import MarkdownContent from './markdown_content'
import InviteForm from './invite_form'
import FormCompleted from './completed'
import { IconInnerShadowTop, IconArrowsDiagonal, IconWritingSign, IconArrowsDiagonalMinimize2, IconX } from '@tabler/icons-vue'
import AppearsOn from './appears_on'
import i18n from './i18n'
import { sanitizeUrl } from '@braintree/sanitize-url'
import { attachHold } from './lizont_maintien'
import { prefetchWave, waveToEnd, signWave } from './lizont_vague'

if (typeof URL.canParse !== 'function') {
  URL.canParse = function (url, base) {
    try {
      const parsed = new URL(url, base)

      return !!parsed
    } catch {
      return false
    }
  }
}

const isEmpty = (obj) => {
  if (obj == null) return true

  if (Array.isArray(obj)) {
    return obj.length === 0
  }

  if (typeof obj === 'string') {
    return obj.trim().length === 0
  }

  if (typeof obj === 'object') {
    return Object.keys(obj).length === 0
  }

  if (obj === false) {
    return true
  }

  return false
}

export default {
  name: 'SubmissionForm',
  // #1312 : le bouton qu'on garde enfoncé pour signer. La valeur dit s'il est actif (la fenêtre de signature seulement).
  directives: {
    lzHold: {
      mounted (el, binding) {
        const vm = binding.instance

        el._lzHold = attachHold(el, {
          onState: (state) => vm.lzHoldState(state),
          // La vague de la librairie suit le maintien : elle se rassemble, se replie, ou part au bout (lizont_vague.js).
          onHold: (p, firm) => {
            if (p === 0) vm.lzWave?.arm(el)
            vm.lzWave?.hold(p, firm, el)
          },
          onRelease: () => vm.lzWave?.release(),
          // La validation : la décharge entière dans le pavé (discharge() sans argument ; une intensité de 0 à 1 sinon), puis la vague part pendant qu'elle s'éteint (environ 300 ms).
          onDone: (rect) => {
            vm.lzWaveFrom = rect
            vm.$refs.currentStep?.charge?.discharge()
            vm.lzLaunch = vm.lzWave?.launch(300) || null
          }
        })
        el._lzHold.setActive(binding.value)
        vm.lzHoldCtl = el._lzHold
      },
      updated (el, binding) {
        if (binding.value !== binding.oldValue) el._lzHold?.setActive(binding.value)
      },
      beforeUnmount (el, binding) {
        el._lzHold?.destroy()
        if (binding.instance.lzHoldCtl === el._lzHold) binding.instance.lzHoldCtl = null
      }
    }
  },
  components: {
    FieldAreas,
    AccessibilityAreas,
    Search,
    ImageStep,
    SignatureStep,
    AppearsOn,
    IconWritingSign,
    AttachmentStep,
    InitialsStep,
    VerificationStep,
    KbaStep,
    InviteForm,
    MultiSelectStep,
    IconInnerShadowTop,
    DateStep,
    IconArrowsDiagonal,
    TextStep,
    NumberStep,
    FormulaFieldAreas,
    PhoneStep,
    MarkdownContent,
    PaymentStep,
    IconArrowsDiagonalMinimize2,
    IconX,
    FormCompleted
  },
  provide () {
    return {
      baseUrl: this.baseUrl,
      fetchOptions: this.fetchOptions,
      scrollIntoArea: this.scrollIntoArea,
      scrollIntoField: this.scrollIntoField,
      t: this.t
    }
  },
  props: {
    submitter: {
      type: Object,
      required: true
    },
    inviteSubmitters: {
      type: Array,
      required: false,
      default: () => []
    },
    fetchOptions: {
      type: Object,
      required: false,
      default: () => ({})
    },
    optionalInviteSubmitters: {
      type: Array,
      required: false,
      default: () => []
    },
    withSignatureId: {
      type: Boolean,
      required: false,
      default: false
    },
    scrollPadding: {
      type: String,
      required: false,
      default: '-80px'
    },
    orderAsOnPage: {
      type: Boolean,
      required: false,
      default: false
    },
    onlyRequiredFields: {
      type: Boolean,
      required: false,
      default: false
    },
    requireSigningReason: {
      type: Boolean,
      required: false,
      default: false
    },
    canSendEmail: {
      type: Boolean,
      required: false,
      default: false
    },
    completeButtonToRef: {
      type: Object,
      required: false,
      default: null
    },
    searchContainer: {
      type: Object,
      required: false,
      default: null
    },
    completeButtonContainer: {
      type: Object,
      required: false,
      default: null
    },
    completeButtonScrollContainer: {
      type: Object,
      required: false,
      default: null
    },
    schema: {
      type: Array,
      required: false,
      default: () => []
    },
    attachments: {
      type: Array,
      required: false,
      default: () => []
    },
    withFieldPlaceholder: {
      type: Boolean,
      required: false,
      default: false
    },
    scrollEl: {
      type: Object,
      required: false,
      default: null
    },
    onComplete: {
      type: Function,
      required: false,
      default () {
        return () => {}
      }
    },
    expand: {
      type: Boolean,
      required: false,
      default: null
    },
    rememberSignature: {
      type: Boolean,
      required: false,
      default: false
    },
    minimize: {
      type: Boolean,
      required: false,
      default: false
    },
    validate: {
      type: Boolean,
      required: false,
      default: true
    },
    withDisclosure: {
      type: Boolean,
      required: false,
      default: false
    },
    reuseSignature: {
      type: Boolean,
      required: false,
      default: true
    },
    withFieldLabels: {
      type: Boolean,
      required: false,
      default: true
    },
    withConfetti: {
      type: Boolean,
      required: false,
      default: false
    },
    nativePlatform: {
      type: String,
      required: false,
      default: ''
    },
    autoscrollFields: {
      type: Boolean,
      required: false,
      default: true
    },
    showFieldNames: {
      type: Boolean,
      required: false,
      default: true
    },
    withQrButton: {
      type: Boolean,
      required: false,
      default: false
    },
    withTypedSignature: {
      type: Boolean,
      required: false,
      default: true
    },
    isBreakpointMd: {
      type: Boolean,
      required: false,
      default: true
    },
    baseUrl: {
      type: String,
      required: false,
      default: ''
    },
    filledFieldsIndex: {
      type: Object,
      required: false,
      default: null
    },
    withAccessibilityAreas: {
      type: Boolean,
      required: false,
      default: null
    },
    fields: {
      type: Array,
      required: false,
      default: () => []
    },
    backgroundColor: {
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
    prefillSignature: {
      type: Object,
      required: false,
      default: null
    },
    prefillInitials: {
      type: Object,
      required: false,
      default: null
    },
    currentUser: {
      type: Object,
      required: false,
      default: null
    },
    allowToSkip: {
      type: Boolean,
      required: false,
      default: false
    },
    goToLast: {
      type: Boolean,
      required: false,
      default: true
    },
    isDemo: {
      type: Boolean,
      required: false,
      default: false
    },
    dryRun: {
      type: Boolean,
      required: false,
      default: false
    },
    withSearch: {
      type: Boolean,
      required: false,
      default: false
    },
    withClickEvents: {
      type: Boolean,
      required: false,
      default: true
    },
    viewToken: {
      type: String,
      required: false,
      default: ''
    },
    attribution: {
      type: Boolean,
      required: false,
      default: true
    },
    language: {
      type: String,
      required: false,
      default: ''
    },
    paymentProvider: {
      type: String,
      required: false,
      default: ''
    },
    values: {
      type: Object,
      required: false,
      default: () => ({})
    },
    authenticityToken: {
      type: String,
      required: false,
      default: ''
    },
    i18n: {
      type: Object,
      required: false,
      default: () => ({})
    },
    withSendCopyButton: {
      type: Boolean,
      required: false,
      default: true
    },
    withDownloadButton: {
      type: Boolean,
      required: false,
      default: true
    },
    completedRedirectUrl: {
      type: String,
      required: false,
      default: ''
    },
    completedButton: {
      type: Object,
      required: false,
      default: () => ({})
    },
    completedMessage: {
      type: Object,
      required: false,
      default: () => ({})
    }
  },
  data () {
    return {
      isCompleted: false,
      isInvite: false,
      isFormVisible: this.expand !== false,
      hasLizontBar: !!document.getElementById('lz_cta'),
      lzHold: 'idle',
      lzWaveFrom: null,
      lzLaunch: null,
      lizontRead: !document.getElementById('lz_cta'),
      showFillAllRequiredFields: false,
      currentStep: 0,
      isShowContinue: false,
      enableScrollIntoField: true,
      phoneVerifiedValues: {},
      orientation: screen?.orientation?.type,
      isSubmitting: false,
      isSubmittingComplete: false,
      submittedValues: {},
      isFormStarted: false,
      recalculateButtonDisabledKey: '',
      isAccessibilityMode: false,
      isMathLoaded: false,
      isSearchOpen: false,
      searchQuery: ''
    }
  },
  computed: {
    isMobile () {
      const isMobileSafariIos = 'ontouchstart' in window && navigator.maxTouchPoints > 0 && /AppleWebKit/i.test(navigator.userAgent)

      return isMobileSafariIos || /android|iphone|ipad/i.test(navigator.userAgent)
    },
    readonlyConditionalFieldValues () {
      return this.readonlyConditionalFields.reduce((acc, f) => {
        acc[f.uuid] = isEmpty(this.values[f.uuid]) ? f.default_value : this.values[f.uuid]

        return acc
      }, {})
    },
    readonlyFieldValues () {
      return this.readonlyFields.reduce((acc, f) => {
        acc[f.uuid] = isEmpty(this.values[f.uuid]) ? f.default_value : this.values[f.uuid]

        return acc
      }, {})
    },
    attachmentConditionsIndex () {
      const cache = {}

      return this.schema.reduce((acc, item) => {
        if (item.conditions?.length) {
          if (item.conditions.every((c) => this.fieldsUuidIndex[c.field_uuid])) {
            acc[item.attachment_uuid] = this.checkFieldConditions(item, cache)
          } else {
            acc[item.attachment_uuid] = true
          }
        } else {
          acc[item.attachment_uuid] = true
        }

        return acc
      }, {})
    },
    emptyValueRequiredStep () {
      return this.stepFields.find((fields, index) => {
        return fields.some((f) => {
          return f.required && isEmpty(this.values[f.uuid])
        })
      })
    },
    showCompleteButton () {
      return this.completeButtonContainer && !this.isCompleted && !this.isInvite && this.isFormStarted &&
        !this.stepFields.find((fields) => fields.some((f) => f.required && isEmpty(this.submittedValues[f.uuid])))
    },
    // #1202, comme chez Yousign : on lit le document jusqu'en bas avant d'ouvrir la fenêtre de signature (une preuve
    // de lecture de plus) ; le bouton fait alors défiler la page au lieu d'être grisé.
    lizontGate () {
      return !this.lizontRead && this.currentField?.type === 'signature' && !this.isFormVisible && !this.isCompleted
    },
    lzHoldHint () {
      if (this.lzHold === 'early') return 'Gardez le bouton enfoncé jusqu’au bout pour signer.'
      if (this.lzHold === 'confirm') return 'Touchez une seconde fois pour confirmer votre signature.'

      return 'Pour signer, gardez le bouton enfoncé environ une seconde (ou maintenez Espace ou Entrée).'
    },
    isSignatureSheet () {
      return ['signature', 'initials'].includes(this.currentField?.type)
    },
    lizontSubmitText () {
      if (this.isSignatureSheet) {
        if (this.lzHold === 'confirm') return 'Touchez encore pour signer'
        if (this.lzHold === 'early') return 'Gardez appuyé jusqu’au bout'

        return 'Restez appuyé pour signer'
      }
      const text = this.submitButtonText

      return text === this.t('next') || text === this.t('submit') ? 'Continuer' : 'Terminer'
    },
    submitButtonText () {
      if (this.alwaysMinimize) {
        return this.t('submit')
      } else if (!this.onlyRequiredFields && this.stepFields.length === this.currentStep + 1) {
        if (this.currentField.type === 'signature') {
          return this.t('sign_and_complete')
        } else {
          return this.t('complete')
        }
      } else if (this.onlyRequiredFields && !this.findNextStep(this.currentStep)) {
        if (this.currentField.type === 'signature') {
          return this.t('sign_and_complete')
        } else {
          return this.t('complete')
        }
      } else {
        return this.t('next')
      }
    },
    alwaysMinimize () {
      return this.minimize || (this.orientation?.includes('landscape') && this.isMobile && parseInt(window.innerHeight) < 550)
    },
    hasMultipleDocuments () {
      return Object.keys(
        this.stepFields.reduce((acc, fields) => {
          fields.forEach((f) => {
            f.areas?.forEach((a) => {
              acc[a.attachment_uuid] = 1
            })
          })
          return acc
        }, {})
      ).filter(Boolean).length > 1
    },
    currentStepFields () {
      return this.stepFields[this.currentStep] || []
    },
    browserLanguage () {
      return (navigator.language || navigator.userLanguage || 'en').split('-')[0]
    },
    queryParams () {
      return new URLSearchParams(window.location.search)
    },
    submitterSlug () {
      return this.submitter.slug
    },
    fieldsUuidIndex () {
      return this.fields.reduce((acc, f) => {
        acc[f.uuid] = f

        return acc
      }, {})
    },
    formulaFieldsUuidIndex () {
      return this.fields.reduce((acc, f) => {
        if (f.preferences?.formula && f.type !== 'payment') {
          acc[f.uuid] = f
        }

        return acc
      }, {})
    },
    readonlyValues () {
      return this.fields.reduce((acc, f) => {
        if (f.readonly) {
          acc[f.uuid] = isEmpty(this.values[f.uuid]) ? f.default_value : this.values[f.uuid]
        }

        return acc
      }, {})
    },
    previousInitialsValue () {
      if (this.reuseSignature !== false) {
        const initialsField = this.fields.findLast
          ? this.fields.findLast((field) => field.type === 'initials' && !!this.values[field.uuid])
          : [...this.fields].reverse().find((field) => field.type === 'initials' && !!this.values[field.uuid])

        return this.values[initialsField?.uuid]
      } else {
        return null
      }
    },
    isAnonymousChecboxes () {
      if (this.currentField) {
        return this.currentField.type === 'checkbox' && this.currentStepFields.every((e) => !e.name && !e.required) && this.currentStepFields.length > 4
      } else {
        return false
      }
    },
    isButtonDisabled () {
      if (this.recalculateButtonDisabledKey) {
        return this.isSubmitting ||
        (this.currentField.required && ['image', 'file', 'multiple'].includes(this.currentField.type) && !this.values[this.currentField.uuid]?.length) ||
        (this.currentField.required && this.currentField.type === 'signature' && !this.values[this.currentField.uuid]?.length && this.$refs.currentStep && !this.$refs.currentStep.isSignatureStarted) ||
        // #1316 (variante B) : en mode Dessiner, le bouton s'allume quand la charge a fini de courir dans la rainure.
        (this.currentField.type === 'signature' && this.$refs.currentStep && this.$refs.currentStep.waitsForCharge) ||
        (this.currentField.required && this.currentField.type === 'initials' && !this.values[this.currentField.uuid]?.length && this.$refs.currentStep && !this.$refs.currentStep.isInitialsStarted)
      } else {
        return false
      }
    },
    currentField () {
      return this.currentStepFields[0]
    },
    readonlyConditionalFields () {
      return this.readonlyFields.filter((f) => f.conditions?.length)
    },
    // #1202 : ce que le moteur pose seul pour ce signataire (date de signature, mention datée), dit dans la fenêtre.
    lizontStamped () {
      const dated = (f) => typeof f.default_value === 'string' && /\{\{?date\}\}?/.test(f.default_value)

      return {
        date: this.readonlyFields.some((f) => f.type === 'date' && dated(f)),
        mention: this.readonlyFields.some((f) => f.type !== 'date' && dated(f))
      }
    },
    readonlyFields () {
      const cache = {}

      return this.fields.filter((f) => f.readonly && this.checkFieldConditions(f, cache) && this.checkFieldDocumentsConditions(f))
    },
    stepFields () {
      const verificationFields = []

      const sortedFields = this.fields.reduce((acc, f) => {
        if (f.type === 'verification' || f.type === 'kba') {
          verificationFields.push(f)
        } else if (!f.readonly) {
          acc.push(f)
        }

        return acc
      }, [])

      if (this.orderAsOnPage) {
        const fieldAreasIndex = {}
        const attachmentUuids = Object.keys(this.attachmentConditionsIndex)

        const sortArea = (aArea, bArea) => {
          if (aArea.attachment_uuid === bArea.attachment_uuid) {
            if (aArea.page === bArea.page) {
              if (Math.abs(aArea.y - bArea.y) < 0.01) {
                if (aArea.x === bArea.x) {
                  return 0
                } else {
                  return aArea.x - bArea.x
                }
              } else {
                return aArea.y - bArea.y
              }
            } else {
              return aArea.page - bArea.page
            }
          } else {
            return attachmentUuids.indexOf(aArea.attachment_uuid) - attachmentUuids.indexOf(bArea.attachment_uuid)
          }
        }

        sortedFields.sort((aField, bField) => {
          const aArea = (fieldAreasIndex[aField.uuid] ||= [...(aField.areas || [])].sort(sortArea)[0])
          const bArea = (fieldAreasIndex[bField.uuid] ||= [...(bField.areas || [])].sort(sortArea)[0])

          if (aArea && bArea) {
            return sortArea(aArea, bArea)
          } else {
            return 0
          }
        })
      }

      if (verificationFields.length) {
        sortedFields.push(verificationFields.pop())
      }

      const cache = {}

      const steps = sortedFields.reduce((acc, f) => {
        const prevStep = acc[acc.length - 1]

        if (this.checkFieldConditions(f, cache) && this.checkFieldDocumentsConditions(f)) {
          if (f.type === 'checkbox' && Array.isArray(prevStep) && prevStep[0].type === 'checkbox' && !f.description) {
            prevStep.push(f)
          } else {
            acc.push([f])
          }
        }

        return acc
      }, [])

      return this.lizontSignLast(steps)
    },
    formulaFields () {
      const cache = {}

      return this.fields.filter((f) => f.preferences?.formula && f.type !== 'payment' && this.checkFieldConditions(f, cache) && this.checkFieldDocumentsConditions(f))
    },
    attachmentsIndex () {
      return this.attachments.reduce((acc, a) => {
        acc[a.uuid] = a

        return acc
      }, {})
    },
    submitPath () {
      return `/s/${this.submitterSlug}`
    }
  },
  watch: {
    // #1312 : un envoi refusé (champ manquant, réseau) rend le bouton prêt ; la vague se précharge à l'ouverture.
    isSubmitting (value) {
      if (!value && !this.isCompleted) {
        this.lzHoldCtl?.reset()

        // L'envoi a échoué : la vague partie se replie, l'erreur s'affiche comme avant.
        if (this.lzLaunch) {
          this.lzWave?.abort()
          this.lzLaunch = null
        }
      }
    },
    isFormVisible (value) {
      if (value && this.isSignatureSheet && this.hasLizontBar) {
        prefetchWave()
        this.$nextTick(() => this.lzWave?.arm(this.$refs.submitButton))
      } else if (!value && !this.isCompleted) {
        this.lzWave?.disarm()
      }
    },
    isSignatureSheet (value) {
      if (value && this.isFormVisible && this.hasLizontBar) this.$nextTick(() => this.lzWave?.arm(this.$refs.submitButton))
    },
    lizontGate: {
      immediate: true,
      handler (value) {
        document.body.classList.toggle('lz-unread', !!value)
      }
    },
    expand (value) {
      this.isFormVisible = value
    },
    currentStepFields (value) {
      if (isEmpty(value) && this.currentStep > 0) {
        this.currentStep -= 1
      }
    },
    attachmentConditionsIndex: {
      deep: true,
      immediate: true,
      handler (value) {
        this.$nextTick(() => {
          const root = this.$root.$el.parentNode.getRootNode()

          for (const key in value) {
            const doc = root.querySelector(`[id="document-${key}"`)

            if (doc) {
              doc.classList.toggle('hidden', !value[key])
            }
          }
        })
      }
    }
  },
  beforeUnmount () {
    screen?.orientation?.removeEventListener('change', this.onOrientationChange)
    this.lzWave?.disarm()

    window.removeEventListener('keydown', this.onWindowKeydown)
  },
  mounted () {
    this.submittedValues = JSON.parse(JSON.stringify(this.values))

    // #1312 : la vague du maintien (non réactive), préparée à l'ouverture de la fenêtre de signature.
    this.lzWave = this.hasLizontBar ? signWave() : null

    screen?.orientation?.addEventListener('change', this.onOrientationChange)

    window.addEventListener('keydown', this.onWindowKeydown)

    if (this.currentUser) {
      this.fields.forEach((field) => {
        if (field.readonly || field.type !== 'text') {
          return
        }

        const fieldName = (field.name || '').toLowerCase()

        let value

        if (fieldName === 'full name' || fieldName === 'legal name') {
          value = this.currentUser.full_name
        } else if (fieldName === 'first name') {
          value = this.currentUser.first_name
        } else if (fieldName === 'last name') {
          value = this.currentUser.last_name
        }

        if (value) {
          this.values[field.uuid] ??= value
        }
      })
    }

    this.fields.forEach((field) => {
      if (field.default_value && !field.readonly) {
        this.values[field.uuid] ||= field.default_value
      }
    })

    if (this.queryParams.get('field_uuid')) {
      const stepIndex = this.stepFields.findIndex((fields) => {
        return fields.some((f) => f.uuid === this.queryParams.get('field_uuid'))
      })

      this.currentStep = Math.max(stepIndex, 0)
    } else if (this.goToLast) {
      const requiredEmptyStepIndex = this.stepFields.indexOf(this.stepFields.find((fields) => fields.some((f) => f.required && !this.submittedValues[f.uuid])))
      const lastFilledStepIndex = this.stepFields.indexOf(this.stepFields.findLast
        ? this.stepFields.findLast((fields) => fields.some((f) => !!this.submittedValues[f.uuid]))
        : [...this.stepFields].reverse().find((fields) => fields.some((f) => !!this.submittedValues[f.uuid]))) + 1

      const indexesList = [this.stepFields.length - 1]

      if (requiredEmptyStepIndex !== -1 && (!this.onlyRequiredFields || this.stepFields[requiredEmptyStepIndex].some((f) => f.required))) {
        indexesList.push(requiredEmptyStepIndex)
      }

      if (lastFilledStepIndex !== -1 && (!this.onlyRequiredFields || this.stepFields[lastFilledStepIndex].some((f) => f.required))) {
        indexesList.push(lastFilledStepIndex)
      }

      this.currentStep = Math.min(...indexesList)
    }

    if (document.body?.clientWidth >= 768 && this.expand !== true && ['signature', 'initials', 'file', 'image'].includes(this.currentField?.type)) {
      this.minimizeForm()
    }

    if (this.alwaysMinimize) {
      this.minimizeForm()
    }

    if (!this.lizontRead) {
      this.lizontReadCheck = () => {
        if (!document.body.classList.contains('lz-started')) return

        const pages = document.querySelectorAll('page-container')
        const last = pages[pages.length - 1]

        if (!last) return

        const rect = last.getBoundingClientRect()
        const bar = document.querySelector('.lz-bar')
        const visibleBottom = window.innerHeight - (bar ? bar.offsetHeight : 0)

        if (rect.height > 0 && rect.bottom <= visibleBottom + rect.height * 0.08) {
          this.lizontRead = true
          document.removeEventListener('scroll', this.lizontReadCheck, true)
          window.removeEventListener('resize', this.lizontReadCheck)
        }
      }

      document.addEventListener('scroll', this.lizontReadCheck, { capture: true, passive: true })
      window.addEventListener('resize', this.lizontReadCheck)
      this.lizontReadTimer = setInterval(() => {
        if (this.lizontRead) return clearInterval(this.lizontReadTimer)
        this.lizontReadCheck()
      }, 400)
    }

    const isMobile = 'ontouchstart' in window && navigator.maxTouchPoints > 0 && /AppleWebKit|android/i.test(navigator.userAgent)

    if (isMobile || /iPhone|iPad|iPod/i.test(navigator.userAgent)) {
      this.$nextTick(() => {
        const root = this.$root.$el.parentNode.getRootNode()
        const scrollbox = root.getElementById('scrollbox')
        const parent = root.body || root.querySelector('div')

        parent.style.overflow = 'hidden'

        scrollbox.classList.add('h-full', 'overflow-y-auto')
        scrollbox.parentNode.classList.add('h-screen', 'h-[100dvh]', 'overflow-y-auto')
        scrollbox.parentNode.style.maxHeight = '-webkit-fill-available'
      })
    }

    this.$nextTick(() => {
      this.recalculateButtonDisabledKey = Math.random()

      if (!this.dryRun) {
        Promise.all(this.withClickEvents
          ? [
              this.maybeTrackEmailClick(),
              this.maybeTrackSmsClick()
            ]
          : []).finally(() => {
          this.trackViewForm()
        })
      }
    })
  },
  methods: {
    // #1316 (variante B) : le bouton s'allume au bout de la charge, d'un éclat bref (classe retirée après l'animation).
    wakeSubmitButton () {
      this.$nextTick(() => {
        const btn = this.$refs.submitButton

        if (!btn || !btn.classList) return

        btn.classList.remove('lz-btn-awake')
        void btn.offsetWidth
        btn.classList.add('lz-btn-awake')
        setTimeout(() => btn.classList.remove('lz-btn-awake'), 900)
      })
    },
    normalizeFormula: FormulaFieldAreas.methods.normalizeFormula,
    calculateFormula: FormulaFieldAreas.methods.calculateFormula,
    dateFormulaValue: FormulaFieldAreas.methods.dateFormulaValue,
    evalTextFormula: FormulaFieldAreas.methods.evalTextFormula,
    loadCalculator () {
      this.calculatorPromise ||= import('./calculator').then(({ Calculator }) => {
        this.math = new Calculator()
        this.isMathLoaded = true
      })
    },
    t (key) {
      return this.i18n[key] || i18n[this.language?.toLowerCase()]?.[key] || i18n[this.browserLanguage]?.[key] || i18n.en[key] || key
    },
    loadTextRuns () {
      this.textRunsPromise ||= fetch(this.baseUrl + `/s/${this.submitterSlug}/metadata`, {
        ...this.fetchOptions
      }).then((resp) => resp.json()).then((data) => data.text_runs || {}).catch(() => ({}))

      return this.textRunsPromise
    },
    onWindowKeydown (event) {
      if ((event.ctrlKey || event.metaKey) && event.key === 'f' && this.withSearch && this.searchContainer && !this.nativePlatform) {
        event.preventDefault()

        this.isSearchOpen = true

        this.$nextTick(() => this.$refs.search.focusInput())
      } else if (event.key === 'Escape' && this.isSearchOpen) {
        this.isSearchOpen = false
      }
    },
    onOrientationChange (event) {
      this.orientation = event.target.type
    },
    checkFieldDocumentsConditions (field) {
      if (field.areas?.length) {
        return field.areas.some((area) => {
          return this.attachmentConditionsIndex[area.attachment_uuid]
        })
      } else {
        return true
      }
    },
    checkFieldConditions (field, cache = {}) {
      const cacheKey = field.uuid || field.attachment_uuid

      if (cache[cacheKey] !== undefined) {
        return cache[cacheKey]
      }

      if (field.conditions?.length) {
        const result = field.conditions.reduce((acc, cond) => {
          if (cond.operation === 'or') {
            acc.push(acc.pop() || this.checkFieldCondition(cond, cache))
          } else {
            acc.push(this.checkFieldCondition(cond, cache))
          }

          return acc
        }, [])

        cache[cacheKey] = !result.includes(false)
      } else {
        cache[cacheKey] = true
      }

      return cache[cacheKey]
    },
    checkFieldCondition (condition, cache = {}) {
      const field = this.fieldsUuidIndex[condition.field_uuid]

      if (['not_empty', 'checked', 'equal', 'contains', 'greater_than', 'less_than'].includes(condition.action) && field && !this.checkFieldConditions(field, cache)) {
        return false
      }

      const defaultValue = !field || isEmpty(field.default_value) ? null : field.default_value
      const isFormulaField = !!field?.preferences?.formula && field.type !== 'payment'

      if (isFormulaField && !this.isMathLoaded) {
        this.loadCalculator()
      }

      const formulaValue = isFormulaField && this.isMathLoaded
        ? (field.type === 'text' ? this.evalTextFormula(field) : this.calculateFormula(field))
        : null
      const fieldValue = formulaValue ?? this.values[condition.field_uuid] ?? defaultValue

      if (['empty', 'unchecked'].includes(condition.action)) {
        return isEmpty(fieldValue)
      } else if (['not_empty', 'checked'].includes(condition.action)) {
        return !isEmpty(fieldValue)
      } else if ((field?.type === 'number' && ['equal', 'not_equal', 'greater_than', 'less_than'].includes(condition.action)) || (['radio', 'select'].includes(field?.type) && ['greater_than', 'less_than'].includes(condition.action))) {
        if (isEmpty(fieldValue) || isEmpty(condition.value)) return false

        const actual = parseFloat(fieldValue)
        const expected = parseFloat(condition.value)

        if (Number.isNaN(actual) || Number.isNaN(expected)) return false

        if (condition.action === 'equal') return Math.abs(actual - expected) < Number.EPSILON
        if (condition.action === 'not_equal') return Math.abs(actual - expected) > Number.EPSILON
        if (condition.action === 'greater_than') return actual > expected
        if (condition.action === 'less_than') return actual < expected

        return false
      } else if (['equal', 'contains'].includes(condition.action) && field) {
        if (field.options) {
          const option = field.options.find((o) => o.uuid === condition.value)

          if (option) {
            const values = [fieldValue].flat()

            return values.includes(this.optionValue(option, field.options.indexOf(option)))
          } else {
            return false
          }
        } else {
          return [fieldValue].flat().includes(condition.value)
        }
      } else if (['not_equal', 'does_not_contain'].includes(condition.action) && field) {
        if (field.options) {
          const option = field.options.find((o) => o.uuid === condition.value)

          if (option) {
            const values = [fieldValue].flat()

            return !values.includes(this.optionValue(option, field.options.indexOf(option)))
          } else {
            return false
          }
        } else {
          return false
        }
      } else {
        return true
      }
    },
    optionValue (option, index) {
      if (option.value) {
        return option.value
      } else {
        return `${this.t('option')} ${index + 1}`
      }
    },
    findNextStep (currentStepIndex) {
      if (this.onlyRequiredFields) {
        return this.stepFields.find((step, index) => index > currentStepIndex && step.some((f) => f.required))
      } else {
        return this.stepFields[currentStepIndex + 1]
      }
    },
    maybeTrackEmailClick () {
      const { queryParams } = this

      if (queryParams.has('t')) {
        const t = queryParams.get('t')

        queryParams.delete('t')
        const newUrl = [window.location.pathname, queryParams.toString()].filter(Boolean).join('?')
        window.history.replaceState({}, document.title, newUrl)

        return fetch(this.baseUrl + `/s/${this.submitterSlug}/click_email`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', ...this.fetchOptions.headers },
          body: JSON.stringify({ t })
        })
      } else {
        return Promise.resolve({})
      }
    },
    maybeTrackSmsClick () {
      const { queryParams } = this

      if (queryParams.has('c')) {
        const c = queryParams.get('c')

        queryParams.delete('c')
        const newUrl = [window.location.pathname, queryParams.toString()].filter(Boolean).join('?')
        window.history.replaceState({}, document.title, newUrl)

        return fetch(this.baseUrl + `/s/${this.submitterSlug}/click_sms`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', ...this.fetchOptions.headers },
          body: JSON.stringify({ c })
        })
      } else {
        return Promise.resolve({})
      }
    },
    trackViewForm () {
      fetch(this.baseUrl + `/s/${this.submitterSlug}/view`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ v: this.viewToken })
      }).then((resp) => {
        if (resp.status === 404) {
          return fetch(this.baseUrl + '/api/submitter_form_views', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ submitter_slug: this.submitterSlug })
          })
        }
      })
    },
    // #1202, comme chez Yousign : on lit, puis on signe UNE fois. Tous les cadres de signature et d'initiales du
    // signataire forment une seule étape, la dernière ; la signature faite dans la fenêtre remplit chaque cadre de
    // signature, et les initiales sont tirées du nom dans la même écriture (fillSignGroup). Une étape de vérification
    // (SMS, pièce) reste après elle. Un document sans signature garde l'ordre de DocuSeal.
    lizontSignLast (steps) {
      // Seuls les cadres OBLIGATOIRES du signataire se remplissent d'un geste (un cadre facultatif reste son étape) ;
      // une signature restreinte à un autre format (dessinée seulement, par exemple) aussi.
      const first = steps.flat().find((f) => f.type === 'signature' && f.required)

      if (!first) return steps

      const format = first.preferences?.format || ''
      // #1312 : les initiales ne se tapent jamais (Yousign : posées seules sur chaque page à la fin) : même facultatives,
      // elles rejoignent le geste unique et sont tirées du nom.
      const joins = (f) => f.type === 'initials' || (f.required && f.type === 'signature' && (f.preferences?.format || '') === format)
      const isSign = (step) => step.every(joins)
      const signSteps = steps.filter(isSign)
      const group = signSteps.flat().sort((a, b) => (a.type === 'signature' ? 0 : 1) - (b.type === 'signature' ? 0 : 1))
      const rest = steps.filter((step) => !isSign(step))
      const tail = rest.length && ['verification', 'kba'].includes(rest[rest.length - 1][0]?.type) ? [rest.pop()] : []

      return [...rest, group, ...tail]
    },
    async fillSignGroup () {
      const step = this.currentStepFields
      const first = step[0]

      if (!first || first.type !== 'signature' || step.length < 2) return

      const value = this.values[first.uuid]

      if (!value) return

      step.forEach((f) => {
        if (f.type === 'signature' && f !== first) this.values[f.uuid] = value
      })

      const initials = step.filter((f) => f.type === 'initials' && isEmpty(this.values[f.uuid]))

      if (initials.length && this.$refs.currentStep?.submitInitials) {
        const uuid = await this.$refs.currentStep.submitInitials()

        if (!uuid) {
          this.$refs.currentStep.lzError = "Vos initiales n'ont pas pu être posées. Vérifiez votre connexion, puis restez appuyé sur le bouton à nouveau."

          throw new Error('initials')
        }

        initials.forEach((f) => { this.values[f.uuid] = uuid })
      }
    },
    previousSignatureValueFor (field) {
      if (this.reuseSignature !== false) {
        const signatureField = this.fields.findLast
          ? this.fields.findLast((f) => f.type === 'signature' && field.preferences?.format === f.preferences?.format && !!this.values[f.uuid])
          : [...this.fields].reverse().find((f) => f.type === 'signature' && field.preferences?.format === f.preferences?.format && !!this.values[f.uuid])

        return this.values[signatureField?.uuid]
      } else {
        return null
      }
    },
    goToStep (stepIndex, scrollToArea = false, clickUpload = false) {
      this.isInvite = false
      this.currentStep = stepIndex
      this.showFillAllRequiredFields = false

      this.$nextTick(() => {
        this.recalculateButtonDisabledKey = Math.random()

        if (!this.isCompleted) {
          if (scrollToArea) {
            this.$nextTick(() => {
              setTimeout(() => this.scrollIntoField(this.currentField), 1)
            })
          }

          this.enableScrollIntoField = false
          this.$refs.form.querySelector('input[type="date"], input[type="number"], input[type="text"], input[type="tel"], textarea, select')?.focus()
          this.enableScrollIntoField = true

          if (clickUpload && !this.values[this.currentField.uuid] && ['file', 'image'].includes(this.currentField.type)) {
            this.$refs.form.querySelector('input[type="file"]')?.click()
          }
        }
      })
    },
    saveStep (formData) {
      if (!formData && !this.$refs.form) {
        return
      }

      const currentFieldUuids = this.currentStepFields.map((f) => f.uuid)
      const currentFieldType = this.currentField.type

      if (!formData && !this.$refs.form.checkValidity() && currentFieldUuids.every((fieldUuid) => isEmpty(this.submittedValues[fieldUuid]) || !isEmpty(this.values[fieldUuid]))) {
        return
      }

      if (this.dryRun) {
        currentFieldUuids.forEach((fieldUuid) => {
          this.submittedValues[fieldUuid] = this.values[fieldUuid]
        })

        return Promise.resolve({})
      } else if (this.isCompleted) {
        return Promise.resolve({})
      } else {
        return fetch(this.baseUrl + this.submitPath, {
          method: 'POST',
          body: formData || new FormData(this.$refs.form),
          ...this.fetchOptions
        }).then((response) => {
          if (response.status === 200) {
            currentFieldUuids.forEach((fieldUuid) => {
              this.submittedValues[fieldUuid] = this.values[fieldUuid]

              if (currentFieldType === 'phone') {
                this.phoneVerifiedValues[fieldUuid] = this.values[fieldUuid]
              }
            })
          }

          return response
        })
      }
    },
    scrollIntoField (field) {
      if (this.enableScrollIntoField) {
        return this.$refs.areas.scrollIntoField(field)
      }
    },
    scrollIntoArea (area) {
      return this.$refs.areas.scrollIntoArea(area)
    },
    async submitStep (e) {
      this.isSubmitting = true

      const forceComplete = e?.submitter?.getAttribute('name') === 'completed'

      if (forceComplete) {
        this.isSubmittingComplete = true
      }

      const submitStepIndex = this.currentStep

      const stepPromise = this.currentField.type === 'signature'
        ? () => this.$refs.currentStep.submit().then(() => this.fillSignGroup())
        : ['phone', 'initials', 'payment', 'verification', 'kba'].includes(this.currentField.type)
            ? this.$refs.currentStep.submit
            : () => Promise.resolve({})

      stepPromise().then(async () => {
        const emptyRequiredField = this.stepFields.find((fields, index) => {
          if (forceComplete ? index === submitStepIndex : index >= submitStepIndex) {
            return false
          }

          return fields.some((f) => {
            return f.required && (f.type === 'phone' || !this.allowToSkip) && isEmpty(this.submittedValues[f.uuid])
          })
        })

        const formData = new FormData(this.$refs.form)

        // #1202 : les autres cadres de l'étape de signature (mêmes signature, initiales tirées du nom) partent avec elle.
        this.currentStepFields.forEach((f) => {
          if (f !== this.currentField && !isEmpty(this.values[f.uuid]) && !formData.has(`values[${f.uuid}]`)) {
            formData.set(`values[${f.uuid}]`, this.values[f.uuid])
          }
        })

        const isLastStep = (this.onlyRequiredFields ? !this.findNextStep(submitStepIndex) : (submitStepIndex === this.stepFields.length - 1)) || forceComplete

        if (isLastStep && !emptyRequiredField && !this.inviteSubmitters.length && !this.optionalInviteSubmitters.length) {
          formData.append('completed', 'true')
          formData.append('timezone', Intl.DateTimeFormat().resolvedOptions().timeZone)
        }

        let saveStepRequest

        if (!isLastStep && this.phoneVerifiedValues[this.currentField.uuid] && this.phoneVerifiedValues[this.currentField.uuid] === this.values[this.currentField.uuid]) {
          saveStepRequest = Promise.resolve({})
        } else {
          saveStepRequest = this.saveStep(formData)
        }

        await saveStepRequest.then(async (response) => {
          if (response.status === 422 || response.status === 500) {
            const data = await response.json()

            if (data.field_uuid) {
              const field = this.fieldsUuidIndex[data.field_uuid]

              if (field) {
                const step = this.stepFields.findIndex((fields) => fields.includes(field))

                if (step !== -1) {
                  this.goToStep(step, this.autoscrollFields)

                  this.showFillAllRequiredFields = true
                }
              }

              return Promise.reject(new Error('Required field: ' + data.field_uuid))
            } else if (data.error) {
              const i18nKey = data.error.replace(/\s+/g, '_').toLowerCase()

              alert(this.t(i18nKey) !== i18nKey ? this.t(i18nKey) : data.error)
            } else {
              alert(this.t('value_is_invalid'))
            }

            return Promise.reject(new Error(data.error))
          }

          this.isFormStarted = true

          const nextStep = (isLastStep && emptyRequiredField) || (forceComplete ? null : this.findNextStep(submitStepIndex))

          if (nextStep) {
            if (this.alwaysMinimize) {
              this.minimizeForm()
            }

            // #1202 : la fenêtre de signature ne s'ouvre qu'après la lecture jusqu'en bas (lizontGate).
            if (!this.lizontRead && nextStep[0]?.type === 'signature' && this.hasLizontBar) {
              this.minimizeForm()
            }

            this.goToStep(this.stepFields.indexOf(nextStep), this.autoscrollFields)

            if (emptyRequiredField === nextStep) {
              this.showFillAllRequiredFields = true
            }
          } else if (this.inviteSubmitters.length || this.optionalInviteSubmitters.length) {
            this.isInvite = true
          } else {
            this.performComplete(response)
          }
        }).catch(error => {
          console.error(error)
        }).finally(() => {
          this.isSubmitting = false
          this.isSubmittingComplete = false
        })
      }).catch(error => {
        console.log(error)
      }).finally(() => {
        this.isSubmitting = false
        this.isSubmittingComplete = false
      })
    },
    lizontReadOn () {
      const box = document.getElementById('scrollbox')
      const inBox = box && box.scrollHeight > box.clientHeight + 4
      const scroller = inBox ? box : (document.scrollingElement || document.documentElement)
      const reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches
      // #1316 : le dernier pas s'arrête pile au bas de la page (sur iPhone, un défilement animé qui vise au-delà du bas
      // rebondissait : la page montait puis redescendait).
      const view = inBox ? box.clientHeight : window.innerHeight
      const max = Math.max(0, scroller.scrollHeight - view)
      const top = Math.min(max, scroller.scrollTop + Math.round(window.innerHeight * 0.8))

      if (top - scroller.scrollTop < 2) {
        if (this.lizontReadCheck) this.lizontReadCheck()

        return
      }

      scroller.scrollTo({ top, behavior: reduce ? 'auto' : 'smooth' })
    },
    // #1316 : « Signer » ouvre la fenêtre de signature sans faire défiler le document jusqu'au cadre (la fenêtre le
    // couvre ; sur iPhone, la page remontait jusqu'à la page 1 puis redescendait). Les autres champs gardent le défilement.
    openFromBar () {
      this.isFormVisible = true

      if (!(this.hasLizontBar && ['signature', 'initials'].includes(this.currentField?.type))) {
        this.$nextTick(() => this.scrollIntoField(this.currentField))
      }
    },
    lzHoldState (state) {
      this.lzHold = state
      clearTimeout(this.lzHoldTimer)

      if (state === 'early') this.lzHoldTimer = setTimeout(() => { if (this.lzHold === 'early') this.lzHold = 'idle' }, 2600)
    },
    minimizeForm () {
      this.isFormVisible = false
      this.isShowContinue = true
    },
    async performComplete (resp) {
      this.isCompleted = true
      this.isFormVisible = true

      if (this.nativePlatform) {
        window.webkit?.messageHandlers?.native?.postMessage({ type: 'stale' })
      }

      if (resp?.text) {
        const respData = await resp.text()

        if (respData) {
          this.onComplete(JSON.parse(respData))
        }
      }

      // #1312 : la vague est déjà partie du bouton à la fin du maintien : la page n'attend que la scène de fin.
      if (this.completedRedirectUrl && this.lzLaunch) {
        // La vraie page « C'est signé » est demandée tout de suite et glissée dans la vague, qui la révèle ; puis la page
        // elle-même prend la place, sans ses entrées animées (lz=1) : rien ne change à l'œil, plus de temps mort.
        const url = sanitizeUrl(this.completedRedirectUrl)
        const scene = fetch(url, { credentials: 'same-origin' })
          .then((r) => r.ok ? r.text() : '')
          .then((html) => {
            const stage = html && new DOMParser().parseFromString(html, 'text/html').querySelector('.lz-stage')

            if (stage) this.lzWave?.showEnd(document.importNode(stage, true))
          })
          .catch(() => {})

        await Promise.all([this.lzLaunch.covered, Promise.race([scene, new Promise((resolve) => setTimeout(resolve, 2500))])])
        // Le temps que la page révélée finisse ses entrées (sceau, carte), puis la vraie page.
        await new Promise((resolve) => setTimeout(resolve, 900))
        window.location.href = url + (url.includes('?') ? '&' : '?') + 'lz=1'

        return
      }

      if (this.completedRedirectUrl) {
        // #1202 : le moment de la signature. La fenêtre se ferme, le document revient, l'encre remplit chaque cadre
        // (area.vue, événement lz-seal), puis la page « C'est signé ». Sans animation (préférence du système) : direct.
        const reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches

        if (!reduce && this.hasLizontBar) {
          this.isFormVisible = false
          document.body.classList.add('lz-sealing')

          const first = this.fields.find((f) => f.type === 'signature' && !isEmpty(this.values[f.uuid]))

          if (first) this.$nextTick(() => this.scrollIntoField(first))

          window.dispatchEvent(new CustomEvent('lz-seal'))

          await new Promise((resolve) => setTimeout(resolve, 1500))

          // #1312 : la vague part du bouton et emporte la page vers « C'est signé » (lizont_vague.js ; sans WebGL : rien).
          let gone = false
          const go = () => {
            if (!gone) window.location.href = sanitizeUrl(this.completedRedirectUrl)
            gone = true
          }

          await waveToEnd({ from: this.lzWaveFrom, onCovered: go })
          go()

          return
        }

        window.location.href = sanitizeUrl(this.completedRedirectUrl)
      } else {
        this.$nextTick(() => {
          const root = this.$root.$el.parentNode?.getRootNode() || document
          const completedEl = root.getElementById('form_completed')

          if (completedEl) {
            completedEl.focus()
          }
        })
      }
    }
  }
}
</script>
