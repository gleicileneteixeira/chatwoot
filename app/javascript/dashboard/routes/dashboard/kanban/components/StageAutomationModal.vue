<script setup>
import { ref, computed, onMounted, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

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

const emit = defineEmits(['close', 'saved']);

const { t } = useI18n();
const store = useStore();
const dialogRef = ref(null);
const moveMessageRef = ref(null);
const reminderMessageRef = ref(null);
const isSaving = ref(false);

const automation = props.stage.stage_automation || {};
const form = ref({
  move_enabled: automation.move_enabled || false,
  move_message: automation.move_message || '',
  reminder_enabled: automation.reminder_enabled || false,
  reminder_interval_value: automation.reminder_interval_value || 24,
  reminder_interval_unit: automation.reminder_interval_unit || 'hours',
  reminder_message: automation.reminder_message || '',
});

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

const intervalUnitOptions = [
  { value: 'hours', label: t('KANBAN.AUTOMATION_INTERVAL_HOURS') },
  { value: 'days', label: t('KANBAN.AUTOMATION_INTERVAL_DAYS') },
];

onMounted(() => {
  dialogRef.value?.open?.();
});

const insertVariable = (target, variable) => {
  const textarea =
    target === 'move' ? moveMessageRef.value : reminderMessageRef.value;
  const text = `{{${variable}}}`;
  const current =
    target === 'move' ? form.value.move_message : form.value.reminder_message;
  if (!textarea) {
    if (target === 'move') form.value.move_message = `${current}${text}`;
    else form.value.reminder_message = `${current}${text}`;
    return;
  }
  const start = textarea.selectionStart ?? current.length;
  const end = textarea.selectionEnd ?? current.length;
  const next = `${current.slice(0, start)}${text}${current.slice(end)}`;
  if (target === 'move') form.value.move_message = next;
  else form.value.reminder_message = next;
  nextTick(() => {
    textarea.focus();
    textarea.setSelectionRange(start + text.length, start + text.length);
  });
};

const saveAutomation = async () => {
  if (
    form.value.reminder_enabled &&
    (!form.value.reminder_interval_value ||
      Number(form.value.reminder_interval_value) <= 0)
  ) {
    useAlert(t('KANBAN.AUTOMATION_REMINDER_INTERVAL_ERROR'));
    return;
  }
  isSaving.value = true;
  try {
    await store.dispatch('kanban/updateStage', {
      id: props.stage.id,
      stage_automation_attributes: {
        move_enabled: form.value.move_enabled,
        move_message: form.value.move_message.trim(),
        reminder_enabled: form.value.reminder_enabled,
        reminder_interval_value: Number(form.value.reminder_interval_value),
        reminder_interval_unit: form.value.reminder_interval_unit,
        reminder_message: form.value.reminder_message.trim(),
      },
    });
    emit('saved');
  } catch (error) {
    useAlert(error.message || t('KANBAN.API.ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="edit"
    width="2xl"
    :title="t('KANBAN.STAGE_AUTOMATION')"
    :show-confirm-button="false"
    @close="$emit('close')"
  >
    <div class="flex flex-col gap-6">
      <section class="flex flex-col gap-3">
        <div class="flex items-center justify-between gap-2">
          <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
            {{ t('KANBAN.AUTOMATION_MOVE_MESSAGE') }}
          </h3>
          <Switch v-model="form.move_enabled" />
        </div>
        <p class="text-xs text-n-slate-11">
          {{ t('KANBAN.AUTOMATION_MOVE_MESSAGE_HELP') }}
        </p>
        <textarea
          ref="moveMessageRef"
          v-model="form.move_message"
          rows="4"
          class="w-full rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          :placeholder="t('KANBAN.AUTOMATION_MESSAGE_PLACEHOLDER')"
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
              @click="insertVariable('move', variable.key)"
            >
              {{ variable.label }}
            </button>
          </div>
        </div>
      </section>

      <section class="flex flex-col gap-3 border-t border-slate-200 pt-4 dark:border-slate-700">
        <div class="flex items-center justify-between gap-2">
          <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
            {{ t('KANBAN.AUTOMATION_REMINDER') }}
          </h3>
          <Switch v-model="form.reminder_enabled" />
        </div>
        <p class="text-xs text-n-slate-11">
          {{ t('KANBAN.AUTOMATION_REMINDER_HELP') }}
        </p>
        <label class="flex flex-wrap items-center gap-2 text-sm text-slate-700 dark:text-slate-200">
          {{ t('KANBAN.AUTOMATION_REMINDER_INTERVAL') }}
          <input
            v-model.number="form.reminder_interval_value"
            type="number"
            min="1"
            class="w-20 rounded-lg border border-slate-300 bg-white px-2 py-1.5 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          />
          <select
            v-model="form.reminder_interval_unit"
            class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          >
            <option
              v-for="option in intervalUnitOptions"
              :key="option.value"
              :value="option.value"
            >
              {{ option.label }}
            </option>
          </select>
        </label>
        <textarea
          ref="reminderMessageRef"
          v-model="form.reminder_message"
          rows="4"
          class="w-full rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          :placeholder="t('KANBAN.AUTOMATION_MESSAGE_PLACEHOLDER')"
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
              @click="insertVariable('reminder', variable.key)"
            >
              {{ variable.label }}
            </button>
          </div>
        </div>
      </section>

      <div>
        <button
          type="button"
          :disabled="isSaving"
          class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
          @click="saveAutomation"
        >
          {{ t('KANBAN.SAVE') }}
        </button>
      </div>
    </div>
  </Dialog>
</template>
