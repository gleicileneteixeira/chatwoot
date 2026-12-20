<script setup>
import { ref, computed, onMounted, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

const props = defineProps({
  stage: {
    type: Object,
    required: true,
  },
  customFieldDefinitions: {
    type: Array,
    default: () => [],
  },
});

const emit = defineEmits(['close', 'sent']);

const { t } = useI18n();
const store = useStore();
const dialogRef = ref(null);
const messageRef = ref(null);
const message = ref('');
const isSending = ref(false);

// O slug tem que ser o mesmo que o servidor usa para resolver
// {{campo.<nome>}} (parameterize com '_' no Ruby).
const fieldSlug = name =>
  name
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '');

const baseVariables = [
  'contato.nome',
  'negocio.titulo',
  'negocio.valor',
  'etapa.nome',
  'funil.nome',
  'agente.nome',
];

const variables = computed(() => [
  ...baseVariables.map(key => ({ key, label: `{{${key}}}` })),
  ...props.customFieldDefinitions.map(definition => ({
    key: `campo.${fieldSlug(definition.name)}`,
    label: definition.name,
  })),
]);

onMounted(() => {
  dialogRef.value?.open?.();
});

const insertVariable = variable => {
  const textarea = messageRef.value;
  const text = `{{${variable}}}`;
  const current = message.value;
  if (!textarea) {
    message.value = `${current}${text}`;
    return;
  }
  const start = textarea.selectionStart ?? current.length;
  const end = textarea.selectionEnd ?? current.length;
  message.value = `${current.slice(0, start)}${text}${current.slice(end)}`;
  nextTick(() => {
    textarea.focus();
    textarea.setSelectionRange(start + text.length, start + text.length);
  });
};

const sendBulkMessage = async () => {
  isSending.value = true;
  try {
    const response = await store.dispatch('kanban/sendStageBulkMessage', {
      id: props.stage.id,
      message: message.value.trim(),
    });
    const count = response?.count || 0;
    if (count > 0) {
      useAlert(t('KANBAN.BULK_MESSAGE_SENT', { count }));
    } else {
      useAlert(t('KANBAN.BULK_MESSAGE_EMPTY'));
    }
    emit('sent');
  } catch (error) {
    useAlert(error.message || t('KANBAN.API.ERROR'));
  } finally {
    isSending.value = false;
  }
};
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="edit"
    width="2xl"
    :title="t('KANBAN.BULK_MESSAGE_TITLE')"
    :show-confirm-button="false"
    @close="$emit('close')"
  >
    <div class="flex flex-col gap-3">
      <p class="text-xs text-n-slate-11">
        {{ t('KANBAN.BULK_MESSAGE_HELP') }}
      </p>
      <textarea
        ref="messageRef"
        v-model="message"
        rows="4"
        class="w-full rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
        :placeholder="t('KANBAN.BULK_MESSAGE_PLACEHOLDER')"
      />
      <div>
        <p class="mb-1 text-xs font-medium text-n-slate-11">
          {{ t('KANBAN.AUTOMATION_VARIABLES') }}
        </p>
        <div class="flex flex-wrap gap-1.5">
          <button
            v-for="variable in variables"
            :key="variable.key"
            type="button"
            class="rounded-full border border-slate-300 px-2 py-1 text-xs text-slate-700 hover:bg-slate-100 dark:border-slate-600 dark:text-slate-200 dark:hover:bg-slate-700"
            :title="`{{${variable.key}}}`"
            @click="insertVariable(variable.key)"
          >
            {{ variable.label }}
          </button>
        </div>
      </div>
      <div>
        <button
          type="button"
          :disabled="isSending || !message.trim()"
          class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
          @click="sendBulkMessage"
        >
          {{ t('KANBAN.BULK_MESSAGE') }}
        </button>
      </div>
    </div>
  </Dialog>
</template>
