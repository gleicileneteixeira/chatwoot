<script setup>
import { reactive, computed, watch, ref, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useVuelidate } from '@vuelidate/core';
import { required, minLength, helpers } from '@vuelidate/validators';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { checkFileSizeLimit } from 'shared/helpers/FileHelper';
import { MAXIMUM_FILE_UPLOAD_SIZE } from 'shared/constants/messages';
import { uploadFile } from 'dashboard/helper/uploadHelper';

import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import TagMultiSelectComboBox from 'dashboard/components-next/combobox/TagMultiSelectComboBox.vue';
import WhatsAppTemplateParser from 'dashboard/components-next/whatsapp/WhatsAppTemplateParser.vue';
import CampaignsAPI from 'dashboard/api/campaigns';

const props = defineProps({
  initialData: {
    type: Object,
    default: null,
  },
});

const emit = defineEmits(['submit', 'cancel']);

const { t, tm } = useI18n();

const formState = {
  uiFlags: useMapGetter('campaigns/getUIFlags'),
  labels: useMapGetter('labels/getLabels'),
  inboxes: useMapGetter('inboxes/getWhatsAppInboxes'),
  globalConfig: useMapGetter('globalConfig/get'),
  getFilteredWhatsAppTemplates: useMapGetter(
    'inboxes/getFilteredWhatsAppTemplates'
  ),
};

const initialState = {
  title: '',
  inboxId: null,
  templateId: null,
  scheduledAt: null,
  selectedAudience: [],
  message: '',
  audienceText: '',
  mediaBlobSignedId: null,
  mediaFileName: '',
  intervalBetweenMessages: null,
  intervalBetweenContacts: null,
  randomizeSender: false,
  senderInboxIds: [],
  sequenceSteps: [],
  spreadsheetRows: [],
  spreadsheetPreview: null,
  spreadsheetError: '',
  sendWindowEnabled: false,
  windowDays: [1, 2, 3, 4, 5],
  windowStart: '09:00',
  windowEnd: '18:00',
};

const state = reactive({ ...initialState });
const templateParserRef = ref(null);
const mediaInputRef = ref(null);
const pendingTemplateSelection = ref(null);
const isUploadingMedia = ref(false);
const isApplyingInitialData = ref(false);
const spreadsheetInputRef = ref(null);
const isImportingSpreadsheet = ref(false);

const selectedInbox = computed(() => {
  if (!state.inboxId) return null;
  return formState.inboxes.value.find(
    inbox => inbox.id === Number(state.inboxId)
  );
});

const addSequenceStep = () => {
  state.sequenceSteps.push({
    kind: 'text',
    content: '',
    mediaBlobSignedId: null,
    mediaFileName: '',
  });
};

const removeSequenceStep = index => {
  state.sequenceSteps.splice(index, 1);
};

const stepMediaInputRef = ref(null);
const stepMediaIndex = ref(null);
const isUploadingStepMedia = ref(false);

const handleStepMediaPick = index => {
  stepMediaIndex.value = index;
  stepMediaInputRef.value?.click();
};

const handleStepMediaSelected = async event => {
  const file = event.target.files?.[0];
  const index = stepMediaIndex.value;
  event.target.value = '';
  if (!file || index === null || index === undefined) return;

  const isMediaFile = file.type?.startsWith('image/');
  if (!isMediaFile) {
    useAlert(t('CAMPAIGN.WHATSAPP.CREATE.FORM.MEDIA.ERROR'));
    return;
  }

  if (!checkFileSizeLimit(file, maxUploadSize.value)) {
    useAlert(
      t('CONVERSATION.FILE_SIZE_LIMIT', {
        MAXIMUM_SUPPORTED_FILE_UPLOAD_SIZE: maxUploadSize.value,
      })
    );
    return;
  }

  isUploadingStepMedia.value = true;
  try {
    const { blobSignedId } = await uploadFile(file);
    state.sequenceSteps[index].mediaBlobSignedId = blobSignedId;
    state.sequenceSteps[index].mediaFileName = file.name;
  } catch (error) {
    useAlert(t('CAMPAIGN.WHATSAPP.CREATE.FORM.MEDIA.UPLOAD_ERROR'));
    state.sequenceSteps[index].mediaBlobSignedId = null;
    state.sequenceSteps[index].mediaFileName = '';
  } finally {
    isUploadingStepMedia.value = false;
  }
};

const removeStepMedia = index => {
  state.sequenceSteps[index].mediaBlobSignedId = null;
  state.sequenceSteps[index].mediaFileName = '';
};

const isUnoapiInbox = computed(
  () => selectedInbox.value?.provider === 'unoapi'
);

const rules = computed(() => {
  const baseRules = {
    title: { required, minLength: minLength(1) },
    inboxId: { required },
    scheduledAt: { required },
  };

  if (isUnoapiInbox.value) {
    const hasUnoapiAudience = helpers.withMessage(
      t('CAMPAIGN.WHATSAPP.CREATE.FORM.UNOAPI_AUDIENCE.ERROR'),
      () =>
        state.audienceText.trim().length > 0 ||
        state.selectedAudience.length > 0 ||
        state.spreadsheetRows.length > 0
    );
    return {
      ...baseRules,
      message: { required, minLength: minLength(1) },
      audienceText: { hasUnoapiAudience },
    };
  }

  return {
    ...baseRules,
    templateId: { required },
    selectedAudience: { required },
  };
});

const v$ = useVuelidate(rules, state);

const isCreating = computed(() => formState.uiFlags.value.isCreating);
const maxUploadSize = computed(
  () =>
    Number(formState.globalConfig.value?.maxFileUploadSizeInMb) ||
    MAXIMUM_FILE_UPLOAD_SIZE
);

const currentDateTime = computed(() => {
  const now = new Date();
  const localTime = new Date(now.getTime() - now.getTimezoneOffset() * 60000);
  return localTime.toISOString().slice(0, 16);
});

const mapToOptions = (items, valueKey, labelKey) =>
  items?.map(item => ({
    value: item[valueKey],
    label: item[labelKey],
  })) ?? [];

const audienceList = computed(() =>
  mapToOptions(formState.labels.value, 'id', 'title')
);

const inboxOptions = computed(() =>
  mapToOptions(formState.inboxes.value, 'id', 'name')
);

const templateOptions = computed(() => {
  if (!state.inboxId || isUnoapiInbox.value) return [];
  const templates = formState.getFilteredWhatsAppTemplates.value(state.inboxId);
  return templates.map(template => {
    const friendlyName = template.name
      .replace(/_/g, ' ')
      .replace(/\b\w/g, l => l.toUpperCase());

    return {
      value: template.id,
      label: `${friendlyName} (${template.language || 'en'})`,
      template,
    };
  });
});

const selectedTemplate = computed(() => {
  if (!state.templateId || !templateOptions.value.length) return null;
  return templateOptions.value.find(option => option.value === state.templateId)
    ?.template;
});

const getErrorMessage = (field, errorKey) => {
  const baseKey = 'CAMPAIGN.WHATSAPP.CREATE.FORM';
  const fieldState = v$.value[field];
  if (!fieldState) return '';
  return fieldState.$error ? t(`${baseKey}.${errorKey}.ERROR`) : '';
};

const formErrors = computed(() => ({
  title: getErrorMessage('title', 'TITLE'),
  inbox: getErrorMessage('inboxId', 'INBOX'),
  template: !isUnoapiInbox.value
    ? getErrorMessage('templateId', 'TEMPLATE')
    : '',
  message: isUnoapiInbox.value ? getErrorMessage('message', 'MESSAGE') : '',
  scheduledAt: getErrorMessage('scheduledAt', 'SCHEDULED_AT'),
  audience: isUnoapiInbox.value
    ? getErrorMessage('audienceText', 'UNOAPI_AUDIENCE')
    : getErrorMessage('selectedAudience', 'AUDIENCE'),
}));

const hasRequiredTemplateParams = computed(() => {
  if (isUnoapiInbox.value) return true;
  return templateParserRef.value?.v$?.$invalid === false || true;
});

const isWindowValid = computed(
  () =>
    !state.sendWindowEnabled ||
    (state.windowDays.length > 0 && state.windowEnd > state.windowStart)
);

const isSubmitDisabled = computed(
  () =>
    v$.value.$invalid ||
    !hasRequiredTemplateParams.value ||
    isUploadingMedia.value ||
    isImportingSpreadsheet.value ||
    !isWindowValid.value
);

const spreadsheetErrorRows = computed(() =>
  (state.spreadsheetPreview?.rows || []).filter(row => row.errors?.length)
);

const toggleWindowDay = day => {
  state.windowDays = state.windowDays.includes(day)
    ? state.windowDays.filter(d => d !== day)
    : [...state.windowDays, day].sort();
};

const downloadSpreadsheetTemplate = () => {
  const csv = 'nome;telefone;valor\nMaria Silva;11987654321;R$ 100,00\n';
  const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv' }));
  const link = document.createElement('a');
  link.href = url;
  link.download = 'modelo-campanha.csv';
  link.click();
  URL.revokeObjectURL(url);
};

const clearSpreadsheet = () => {
  state.spreadsheetRows = [];
  state.spreadsheetPreview = null;
  state.spreadsheetError = '';
};

const handleSpreadsheetSelected = async event => {
  const file = event.target.files?.[0];
  event.target.value = '';
  if (!file) return;

  isImportingSpreadsheet.value = true;
  state.spreadsheetError = '';
  try {
    const { data } = await CampaignsAPI.importPreview(file);
    state.spreadsheetPreview = data;
    state.spreadsheetRows = (data.rows || [])
      .filter(row => !row.errors?.length)
      .map(row => ({
        name: row.name || undefined,
        phone_number: row.phone_number,
        source: 'spreadsheet',
        variables: row.variables || {},
      }));
  } catch (error) {
    const code = error?.response?.data?.error || 'generic';
    state.spreadsheetPreview = null;
    state.spreadsheetRows = [];
    state.spreadsheetError = t(
      `CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.ERRORS.${code}`,
      t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.ERRORS.generic')
    );
  } finally {
    isImportingSpreadsheet.value = false;
  }
};

const formatToUTCString = localDateTime =>
  localDateTime ? new Date(localDateTime).toISOString() : null;

const resetState = () => {
  Object.assign(state, initialState);
  v$.value.$reset();
};

const handleCancel = () => emit('cancel');

const parseUnoapiAudience = () => {
  const lines =
    state.audienceText
      ?.split('\n')
      .map(line => line.trim())
      .filter(line => line.length) || [];

  return lines.map(line => {
    const parts = line.split(';').map(part => part.trim());
    const [
      phoneNumber,
      name,
      identifier,
      email,
      value,
      dueAt,
      scheduledAt,
      waitForSeconds,
    ] = parts;

    const audience = {};
    if (name) audience.name = name;
    if (phoneNumber) audience.phone_number = phoneNumber;
    if (identifier) audience.identifier = identifier;
    if (email) audience.email = email;
    if (value) audience.value = value;
    if (dueAt) audience.due_at = dueAt;
    if (scheduledAt) audience.scheduled_at = scheduledAt;
    if (waitForSeconds && !Number.isNaN(Number(waitForSeconds))) {
      audience.wait_for_seconds = Number(waitForSeconds);
    }
    return audience;
  });
};

const formatUnoapiAudienceText = audience => {
  const rows = (audience || []).filter(
    entry => entry.type !== 'Label' && entry.source !== 'spreadsheet'
  );
  if (!rows.length) return '';

  return rows
    .map(entry => {
      const parts = [
        entry.phone_number || '',
        entry.name || '',
        entry.identifier || '',
        entry.email || '',
        entry.value || '',
        entry.due_at || '',
        entry.scheduled_at || '',
        entry.wait_for_seconds || '',
      ];
      return parts.join(';').replace(/;+$/, '');
    })
    .join('\n');
};

const applyInitialData = async data => {
  if (!data) return;

  isApplyingInitialData.value = true;
  state.title = data.title || '';
  state.inboxId = data.inboxId || null;
  state.templateId = null;
  state.scheduledAt = null;
  state.message = data.message || '';
  state.mediaBlobSignedId = data.mediaBlobSignedId || null;
  state.mediaFileName = data.mediaFileName || '';
  state.intervalBetweenMessages = data.intervalBetweenMessagesSeconds ?? null;
  state.intervalBetweenContacts = data.intervalBetweenContactsSeconds ?? null;
  state.randomizeSender = data.randomizeSender || false;
  state.senderInboxIds = data.senderInboxIds || [];

  const steps = Array.isArray(data.messageSteps) ? data.messageSteps : [];
  if (steps.length > 0) {
    state.message = steps[0]?.content || state.message;
    state.sequenceSteps = steps.slice(1).map(step => ({
      kind: step.kind === 'image' ? 'image' : 'text',
      content: step.content || '',
      mediaBlobSignedId: step.media_blob_signed_id || null,
      mediaFileName: '',
    }));
  } else {
    state.sequenceSteps = [];
  }

  const labelIds = (data.audience || [])
    .filter(entry => entry.type === 'Label')
    .map(entry => entry.id)
    .filter(Boolean);
  state.selectedAudience = labelIds;
  state.audienceText = formatUnoapiAudienceText(data.audience);
  state.spreadsheetRows = (data.audience || [])
    .filter(entry => entry.source === 'spreadsheet')
    .map(entry => ({
      name: entry.name || undefined,
      phone_number: entry.phone_number,
      source: 'spreadsheet',
      variables: entry.variables || {},
    }));
  state.spreadsheetPreview = null;
  const window = data.sendWindow || {};
  state.sendWindowEnabled = window.enabled === true;
  state.windowDays = window.days?.length ? window.days : [1, 2, 3, 4, 5];
  state.windowStart = window.start_time || '09:00';
  state.windowEnd = window.end_time || '18:00';

  const templateParams = data.templateParams || {};
  if (templateParams.name) {
    pendingTemplateSelection.value = {
      name: templateParams.name,
      language: templateParams.language,
    };
  } else {
    pendingTemplateSelection.value = null;
  }

  await nextTick();
  isApplyingInitialData.value = false;
};

const prepareCampaignDetails = () => {
  if (isUnoapiInbox.value) {
    const details = {
      title: state.title,
      message: state.message,
      inbox_id: state.inboxId,
      scheduled_at: formatToUTCString(state.scheduledAt),
      audience: [
        ...state.selectedAudience.map(id => ({ id, type: 'Label' })),
        ...parseUnoapiAudience(),
        ...state.spreadsheetRows,
      ],
      media_blob_signed_id: state.mediaBlobSignedId,
    };

    const intervalBetweenMessages = Number(state.intervalBetweenMessages);
    if (state.intervalBetweenMessages !== null && state.intervalBetweenMessages !== '' && !Number.isNaN(intervalBetweenMessages)) {
      details.interval_between_messages_seconds = intervalBetweenMessages;
    }
    const intervalBetweenContacts = Number(state.intervalBetweenContacts);
    if (state.intervalBetweenContacts !== null && state.intervalBetweenContacts !== '' && !Number.isNaN(intervalBetweenContacts)) {
      details.interval_between_contacts_seconds = intervalBetweenContacts;
    }

    if (state.sendWindowEnabled) {
      details.send_window = {
        enabled: true,
        days: state.windowDays,
        start_time: state.windowStart,
        end_time: state.windowEnd,
        timezone:
          selectedInbox.value?.timezone ||
          Intl.DateTimeFormat().resolvedOptions().timeZone,
      };
    }

    details.randomize_sender = state.randomizeSender;
    if (state.randomizeSender && state.senderInboxIds.length > 0) {
      details.sender_inbox_ids = state.senderInboxIds;
    }

    const extraSteps = state.sequenceSteps
      .map(step => ({
        kind: step.kind === 'image' ? 'image' : 'text',
        content: (step.content || '').trim(),
        media_blob_signed_id: step.mediaBlobSignedId || undefined,
      }))
      .filter(
        step =>
          step.content.length > 0 ||
          (step.kind === 'image' && step.media_blob_signed_id)
      );
    if (extraSteps.length > 0) {
      details.message_steps = [
        { kind: 'text', content: state.message },
        ...extraSteps,
      ];
      // With a sequence, each image step carries its own media; the legacy
      // single campaign media is ignored by the sender, so don't send it.
      delete details.media_blob_signed_id;
    }

    return details;
  }

  const currentTemplate = selectedTemplate.value;
  const parserData = templateParserRef.value;

  if (!currentTemplate) {
    return {
      title: state.title,
      message: '',
      template_params: {},
      inbox_id: state.inboxId,
      scheduled_at: formatToUTCString(state.scheduledAt),
      audience: [],
    };
  }

  const templateContent = parserData?.renderProcessedTemplate?.() || '';

  const templateParams = {
    name: currentTemplate?.name || '',
    namespace: currentTemplate?.namespace || '',
    category: currentTemplate?.category || 'UTILITY',
    language: currentTemplate?.language || 'en_US',
    processed_params: parserData?.processedParams || {},
  };

  return {
    title: state.title,
    message: templateContent,
    template_params: templateParams,
    inbox_id: state.inboxId,
    scheduled_at: formatToUTCString(state.scheduledAt),
    audience: state.selectedAudience?.map(id => ({
      id,
      type: 'Label',
    })),
  };
};

const handleMediaPick = () => {
  mediaInputRef.value?.click();
};

const handleMediaSelected = async event => {
  const file = event.target.files?.[0];
  if (!file) return;

  const isMediaFile =
    file.type?.startsWith('image/') || file.type?.startsWith('video/');
  if (!isMediaFile) {
    useAlert(t('CAMPAIGN.WHATSAPP.CREATE.FORM.MEDIA.ERROR'));
    event.target.value = '';
    return;
  }

  if (!checkFileSizeLimit(file, maxUploadSize.value)) {
    useAlert(
      t('CONVERSATION.FILE_SIZE_LIMIT', {
        MAXIMUM_SUPPORTED_FILE_UPLOAD_SIZE: maxUploadSize.value,
      })
    );
    event.target.value = '';
    return;
  }

  isUploadingMedia.value = true;
  try {
    const { blobSignedId } = await uploadFile(file);
    state.mediaBlobSignedId = blobSignedId;
    state.mediaFileName = file.name;
  } catch (error) {
    useAlert(t('CAMPAIGN.WHATSAPP.CREATE.FORM.MEDIA.UPLOAD_ERROR'));
    state.mediaBlobSignedId = null;
    state.mediaFileName = '';
  } finally {
    isUploadingMedia.value = false;
  }
};

const removeMedia = () => {
  state.mediaBlobSignedId = null;
  state.mediaFileName = '';
  if (mediaInputRef.value) mediaInputRef.value.value = '';
};

const handleSubmit = async () => {
  const isFormValid = await v$.value.$validate();
  if (!isFormValid) return;

  emit('submit', prepareCampaignDetails());
  resetState();
  handleCancel();
};

watch(
  () => state.inboxId,
  () => {
    if (isApplyingInitialData.value) return;
    state.templateId = null;
    state.selectedAudience = [];
    state.message = '';
    state.audienceText = '';
    state.mediaBlobSignedId = null;
    state.mediaFileName = '';
    state.intervalBetweenMessages = null;
    state.intervalBetweenContacts = null;
    state.randomizeSender = false;
    state.senderInboxIds = [];
    state.sequenceSteps = [];
    state.spreadsheetRows = [];
    state.spreadsheetPreview = null;
    state.spreadsheetError = '';
    state.sendWindowEnabled = false;
    state.windowDays = [1, 2, 3, 4, 5];
    state.windowStart = '09:00';
    state.windowEnd = '18:00';
  }
);

watch(
  () => props.initialData,
  data => {
    applyInitialData(data);
  },
  { immediate: true }
);

watch(
  () => templateOptions.value,
  options => {
    if (!pendingTemplateSelection.value || !options.length) return;
    const { name, language } = pendingTemplateSelection.value;
    const match = options.find(option => {
      const template = option.template;
      return (
        template?.name === name &&
        (!language || template?.language === language)
      );
    });
    if (match) {
      state.templateId = match.value;
      pendingTemplateSelection.value = null;
    }
  }
);
</script>

<template>
  <form class="flex flex-col gap-4" @submit.prevent="handleSubmit">
    <Input
      v-model="state.title"
      :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.TITLE.LABEL')"
      :placeholder="t('CAMPAIGN.WHATSAPP.CREATE.FORM.TITLE.PLACEHOLDER')"
      :message="formErrors.title"
      :message-type="formErrors.title ? 'error' : 'info'"
    />

    <div class="flex flex-col gap-1">
      <label for="inbox" class="mb-0.5 text-sm font-medium text-n-slate-12">
        {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.INBOX.LABEL') }}
      </label>
      <ComboBox
        id="inbox"
        v-model="state.inboxId"
        :options="inboxOptions"
        :has-error="!!formErrors.inbox"
        :placeholder="t('CAMPAIGN.WHATSAPP.CREATE.FORM.INBOX.PLACEHOLDER')"
        :message="formErrors.inbox"
        class="[&>div>button]:bg-n-alpha-black2 [&>div>button:not(.focused)]:dark:outline-n-weak [&>div>button:not(.focused)]:hover:!outline-n-slate-6"
      />
    </div>

    <template v-if="!isUnoapiInbox">
      <div class="flex flex-col gap-1">
        <label
          for="template"
          class="mb-0.5 text-sm font-medium text-n-slate-12"
        >
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.TEMPLATE.LABEL') }}
        </label>
        <ComboBox
          id="template"
          v-model="state.templateId"
          :options="templateOptions"
          :has-error="!!formErrors.template"
          :placeholder="t('CAMPAIGN.WHATSAPP.CREATE.FORM.TEMPLATE.PLACEHOLDER')"
          :message="formErrors.template"
          class="[&>div>button]:bg-n-alpha-black2 [&>div>button:not(.focused)]:dark:outline-n-weak [&>div>button:not(.focused)]:hover:!outline-n-slate-6"
        />
        <p class="mt-1 text-xs text-n-slate-11">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.TEMPLATE.INFO') }}
        </p>
      </div>

      <WhatsAppTemplateParser
        v-if="selectedTemplate"
        ref="templateParserRef"
        :template="selectedTemplate"
      />

      <div class="flex flex-col gap-1">
        <label
          for="audience"
          class="mb-0.5 text-sm font-medium text-n-slate-12"
        >
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.AUDIENCE.LABEL') }}
        </label>
        <TagMultiSelectComboBox
          v-model="state.selectedAudience"
          :options="audienceList"
          :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.AUDIENCE.LABEL')"
          :placeholder="t('CAMPAIGN.WHATSAPP.CREATE.FORM.AUDIENCE.PLACEHOLDER')"
          :has-error="!!formErrors.audience"
          :message="formErrors.audience"
          class="[&>div>button]:bg-n-alpha-black2"
        />
      </div>
    </template>

    <template v-else>
      <TextArea
        v-model="state.message"
        :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.MESSAGE.LABEL')"
        :placeholder="t('CAMPAIGN.WHATSAPP.CREATE.FORM.MESSAGE.PLACEHOLDER')"
        show-character-count
        :max-length="4096"
        :message="formErrors.message"
        :message-type="formErrors.message ? 'error' : 'info'"
      />

      <div class="flex flex-col gap-2">
        <label class="text-sm font-medium text-n-slate-12">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.LABEL') }}
        </label>
        <p class="text-xs text-n-slate-11">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.HELP') }}
        </p>
        <input
          ref="stepMediaInputRef"
          type="file"
          accept="image/*"
          class="hidden"
          @change="handleStepMediaSelected"
        />
        <div
          v-for="(step, index) in state.sequenceSteps"
          :key="index"
          class="flex flex-col gap-2 rounded-lg border border-n-weak p-3"
        >
          <div class="flex items-center justify-between">
            <span class="text-xs font-medium text-n-slate-11">
              {{
                t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.STEP', {
                  NUMBER: index + 2,
                })
              }}
            </span>
            <Button
              variant="faded"
              color="ruby"
              type="button"
              icon="i-lucide-x"
              @click="removeSequenceStep(index)"
            />
          </div>
          <div class="flex gap-2">
            <Button
              type="button"
              :variant="step.kind === 'text' ? 'solid' : 'faded'"
              color="slate"
              :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.STEP_TEXT')"
              @click="step.kind = 'text'"
            />
            <Button
              type="button"
              :variant="step.kind === 'image' ? 'solid' : 'faded'"
              color="slate"
              :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.STEP_IMAGE')"
              @click="step.kind = 'image'"
            />
          </div>
          <TextArea
            v-model="step.content"
            :label="
              step.kind === 'image'
                ? t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.STEP_CAPTION_LABEL')
                : t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.STEP_MESSAGE_LABEL')
            "
            :placeholder="
              step.kind === 'image'
                ? t(
                    'CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.STEP_CAPTION_PLACEHOLDER'
                  )
                : t(
                    'CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.STEP_MESSAGE_PLACEHOLDER'
                  )
            "
            show-character-count
            :max-length="4096"
          />
          <div v-if="step.kind === 'image'" class="flex flex-col gap-2">
            <label class="text-sm font-medium text-n-slate-12">
              {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.STEP_MEDIA_LABEL') }}
            </label>
            <div class="flex items-center gap-2">
              <Button
                variant="faded"
                color="slate"
                type="button"
                :label="
                  t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.STEP_MEDIA_BUTTON')
                "
                class="bg-n-alpha-2 text-n-blue-text hover:bg-n-alpha-3"
                :disabled="isUploadingStepMedia"
                @click="handleStepMediaPick(index)"
              />
              <span
                v-if="step.mediaFileName"
                class="text-xs text-n-slate-11 truncate max-w-[12rem]"
              >
                {{ step.mediaFileName }}
              </span>
              <Button
                v-if="step.mediaFileName"
                variant="faded"
                color="ruby"
                type="button"
                icon="i-lucide-x"
                @click="removeStepMedia(index)"
              />
            </div>
          </div>
        </div>
        <div>
          <Button
            variant="faded"
            color="slate"
            type="button"
            :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEQUENCE.ADD_STEP')"
            class="bg-n-alpha-2 text-n-blue-text hover:bg-n-alpha-3"
            @click="addSequenceStep"
          />
        </div>
      </div>

      <div class="flex flex-col gap-1">
        <Input
          v-model="state.intervalBetweenMessages"
          type="number"
          min="0"
          :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.INTERVAL_MESSAGES.LABEL')"
          :placeholder="
            t('CAMPAIGN.WHATSAPP.CREATE.FORM.INTERVAL_MESSAGES.PLACEHOLDER')
          "
        />
        <p class="mt-1 text-xs text-n-slate-11">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.INTERVAL_MESSAGES.HELP') }}
        </p>
      </div>

      <div class="flex flex-col gap-1">
        <Input
          v-model="state.intervalBetweenContacts"
          type="number"
          min="0"
          :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.INTERVAL_CONTACTS.LABEL')"
          :placeholder="
            t('CAMPAIGN.WHATSAPP.CREATE.FORM.INTERVAL_CONTACTS.PLACEHOLDER')
          "
        />
        <p class="mt-1 text-xs text-n-slate-11">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.INTERVAL_CONTACTS.HELP') }}
        </p>
      </div>

      <div class="flex flex-col gap-2">
        <div class="flex items-center justify-between gap-2">
          <label class="text-sm font-medium text-n-slate-12">
            {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.RANDOMIZE_SENDER.LABEL') }}
          </label>
          <Switch v-model="state.randomizeSender" />
        </div>
        <p class="text-xs text-n-slate-11">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.RANDOMIZE_SENDER.HELP') }}
        </p>
        <div v-if="state.randomizeSender" class="flex flex-col gap-1">
          <label class="mb-0.5 text-sm font-medium text-n-slate-12">
            {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SENDER_INBOXES.LABEL') }}
          </label>
          <TagMultiSelectComboBox
            v-model="state.senderInboxIds"
            :options="inboxOptions"
            :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.SENDER_INBOXES.LABEL')"
            :placeholder="
              t('CAMPAIGN.WHATSAPP.CREATE.FORM.SENDER_INBOXES.PLACEHOLDER')
            "
            class="[&>div>button]:bg-n-alpha-2"
          />
          <p class="mt-1 text-xs text-n-slate-11">
            {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SENDER_INBOXES.HELP') }}
          </p>
        </div>
      </div>

      <div class="flex flex-col gap-1">
        <label
          for="audience"
          class="mb-0.5 text-sm font-medium text-n-slate-12"
        >
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.AUDIENCE.LABEL') }}
        </label>
        <TagMultiSelectComboBox
          v-model="state.selectedAudience"
          :options="audienceList"
          :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.AUDIENCE.LABEL')"
          :placeholder="t('CAMPAIGN.WHATSAPP.CREATE.FORM.AUDIENCE.PLACEHOLDER')"
          :has-error="!!formErrors.audience"
          :message="formErrors.audience"
          class="[&>div>button]:bg-n-alpha-black2"
        />
      </div>

      <TextArea
        v-model="state.audienceText"
        :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.UNOAPI_AUDIENCE.LABEL')"
        :placeholder="
          t('CAMPAIGN.WHATSAPP.CREATE.FORM.UNOAPI_AUDIENCE.PLACEHOLDER')
        "
        :rows="6"
        :message="formErrors.audience"
        :message-type="formErrors.audience ? 'error' : 'info'"
      />
      <div class="flex flex-col gap-2 rounded-lg border border-n-weak p-3">
        <label class="text-sm font-medium text-n-slate-12">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.LABEL') }}
        </label>
        <p class="text-xs text-n-slate-11">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.HELP') }}
        </p>
        <input
          ref="spreadsheetInputRef"
          type="file"
          accept=".csv,text/csv"
          class="hidden"
          @change="handleSpreadsheetSelected"
        />
        <div class="flex flex-wrap gap-2">
          <Button
            variant="faded"
            color="slate"
            type="button"
            :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.BUTTON')"
            class="bg-n-alpha-2 text-n-blue-text hover:bg-n-alpha-3"
            :disabled="isImportingSpreadsheet"
            @click="spreadsheetInputRef?.click()"
          />
          <Button
            variant="faded"
            color="slate"
            type="button"
            :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.TEMPLATE')"
            class="bg-n-alpha-2 text-n-blue-text hover:bg-n-alpha-3"
            @click="downloadSpreadsheetTemplate"
          />
          <Button
            v-if="state.spreadsheetPreview"
            variant="faded"
            color="ruby"
            type="button"
            :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.CLEAR')"
            @click="clearSpreadsheet"
          />
        </div>
        <p v-if="isImportingSpreadsheet" class="text-xs text-n-slate-11">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.IMPORTING') }}
        </p>
        <p v-if="state.spreadsheetError" class="text-xs text-n-ruby-11">
          {{ state.spreadsheetError }}
        </p>
        <template v-if="state.spreadsheetPreview">
          <p class="text-xs font-medium text-n-slate-12">
            {{
              t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.SUMMARY', {
                VALID: state.spreadsheetPreview.valid_count,
                TOTAL: state.spreadsheetPreview.total,
                EXISTING: state.spreadsheetPreview.existing_count,
                NEW: state.spreadsheetPreview.new_count,
                ERRORS: state.spreadsheetPreview.error_count,
                DUPLICATES: state.spreadsheetPreview.duplicate_count,
              })
            }}
          </p>
          <p
            v-if="state.spreadsheetPreview.variables?.length"
            class="text-xs text-n-slate-11 break-words"
          >
            {{
              t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.VARIABLES', {
                VARIABLES: state.spreadsheetPreview.variables
                  .map(v => `#${v}`)
                  .join(', '),
              })
            }}
          </p>
          <ul
            v-if="spreadsheetErrorRows.length"
            class="max-h-32 overflow-y-auto text-xs text-n-ruby-11"
          >
            <li v-for="row in spreadsheetErrorRows" :key="row.line">
              {{
                t('CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.LINE_ERROR', {
                  LINE: row.line,
                  REASON: row.errors
                    .map(e =>
                      t(
                        `CAMPAIGN.WHATSAPP.CREATE.FORM.SPREADSHEET.ERRORS.${e}`
                      )
                    )
                    .join(', '),
                })
              }}
            </li>
          </ul>
        </template>
      </div>

      <div class="flex flex-col gap-2 rounded-lg border border-n-weak p-3">
        <div class="flex items-center justify-between gap-2">
          <label class="text-sm font-medium text-n-slate-12">
            {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEND_WINDOW.LABEL') }}
          </label>
          <Switch v-model="state.sendWindowEnabled" />
        </div>
        <p class="text-xs text-n-slate-11">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEND_WINDOW.HELP') }}
        </p>
        <template v-if="state.sendWindowEnabled">
          <div class="flex flex-wrap gap-1">
            <Button
              v-for="(dayLabel, day) in tm(
                'CAMPAIGN.WHATSAPP.CREATE.FORM.SEND_WINDOW.DAYS'
              )"
              :key="day"
              type="button"
              size="sm"
              :variant="state.windowDays.includes(day) ? 'solid' : 'faded'"
              color="slate"
              :label="dayLabel"
              @click="toggleWindowDay(day)"
            />
          </div>
          <div class="flex flex-wrap gap-3">
            <label class="flex items-center gap-2 text-sm text-n-slate-12">
              {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEND_WINDOW.START') }}
              <input
                v-model="state.windowStart"
                type="time"
                class="rounded-md border border-n-weak bg-n-alpha-black2 px-2 py-1 text-sm text-n-slate-12"
              />
            </label>
            <label class="flex items-center gap-2 text-sm text-n-slate-12">
              {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEND_WINDOW.END') }}
              <input
                v-model="state.windowEnd"
                type="time"
                class="rounded-md border border-n-weak bg-n-alpha-black2 px-2 py-1 text-sm text-n-slate-12"
              />
            </label>
          </div>
          <p v-if="!isWindowValid" class="text-xs text-n-ruby-11">
            {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.SEND_WINDOW.ERROR') }}
          </p>
        </template>
      </div>


      <div
        v-if="state.sequenceSteps.length === 0"
        class="flex flex-col gap-2"
      >
        <label class="text-sm font-medium text-n-slate-12">
          {{ t('CAMPAIGN.WHATSAPP.CREATE.FORM.MEDIA.LABEL') }}
        </label>
        <input
          ref="mediaInputRef"
          type="file"
          accept="image/*,video/*"
          class="hidden"
          @change="handleMediaSelected"
        />
        <div class="flex items-center gap-2">
          <Button
            variant="faded"
            color="slate"
            type="button"
            :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.MEDIA.BUTTON')"
            class="bg-n-alpha-2 text-n-blue-text hover:bg-n-alpha-3"
            @click="handleMediaPick"
          />
          <span
            v-if="state.mediaFileName"
            class="text-xs text-n-slate-11 truncate max-w-[12rem]"
          >
            {{ state.mediaFileName }}
          </span>
          <Button
            v-if="state.mediaFileName"
            variant="faded"
            color="ruby"
            type="button"
            icon="i-lucide-x"
            @click="removeMedia"
          />
        </div>
      </div>
    </template>

    <Input
      v-model="state.scheduledAt"
      :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.SCHEDULED_AT.LABEL')"
      type="datetime-local"
      :min="currentDateTime"
      :placeholder="t('CAMPAIGN.WHATSAPP.CREATE.FORM.SCHEDULED_AT.PLACEHOLDER')"
      :message="formErrors.scheduledAt"
      :message-type="formErrors.scheduledAt ? 'error' : 'info'"
    />

    <div class="flex gap-3 justify-between items-center w-full">
      <Button
        variant="faded"
        color="slate"
        type="button"
        :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.BUTTONS.CANCEL')"
        class="w-full bg-n-alpha-2 text-n-blue-11 hover:bg-n-alpha-3"
        @click="handleCancel"
      />
      <Button
        :label="t('CAMPAIGN.WHATSAPP.CREATE.FORM.BUTTONS.CREATE')"
        class="w-full"
        type="submit"
        :is-loading="isCreating"
        :disabled="isCreating || isSubmitDisabled"
      />
    </div>
  </form>
</template>
