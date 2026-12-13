<script setup>
import { ref, computed, onMounted, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import KanbanConditionRow from './KanbanConditionRow.vue';
import DealLostReasonsAPI from 'dashboard/api/dealLostReasons';

// Construtor de regra de automação do funil: gatilho → condições → ações.
// Usado nas Configurações do funil e na sugestão do funil de repescagem.
const props = defineProps({
  pipeline: {
    type: Object,
    required: true,
  },
  stages: {
    type: Array,
    default: () => [],
  },
  customFieldDefinitions: {
    type: Array,
    default: () => [],
  },
  agents: {
    type: Array,
    default: () => [],
  },
  rule: {
    type: Object,
    default: null,
  },
  // Valores pré-preenchidos (ex.: sugestão da repescagem).
  preset: {
    type: Object,
    default: null,
  },
});

const emit = defineEmits(['close', 'saved']);

const { t } = useI18n();
const store = useStore();
const dialogRef = ref(null);
const isSaving = ref(false);

const lostReasonNames = ref([
  'Não aprovado',
  'Desistiu',
  'Fechou com outro banco',
  'Sem margem',
  'Documento incompleto',
]);
const LOST_REASON_OPTIONS = computed(() => [...lostReasonNames.value, 'Outro']);

const triggerOptions = [
  'deal_moved_to_stage',
  'task_overdue',
  'deal_created',
  'deal_status_changed',
  'deal_stalled',
  'field_changed',
];

const actionTypes = [
  'move_to_stage',
  'change_status',
  'update_field',
  'send_message',
  'call_webhook',
  'create_task',
  'notify_assignee',
];

const statusOptions = [
  { value: 'open', label: t('KANBAN.STATUS_OPEN') },
  { value: 'won', label: t('KANBAN.STATUS_WON') },
  { value: 'lost', label: t('KANBAN.STATUS_LOST') },
];

const priorityOptions = [
  { value: 'none', label: t('KANBAN.PRIORITY_NONE') },
  { value: 'low', label: t('KANBAN.PRIORITY_LOW') },
  { value: 'medium', label: t('KANBAN.PRIORITY_MEDIUM') },
  { value: 'high', label: t('KANBAN.PRIORITY_HIGH') },
];

const fieldChangedOptions = [
  { value: 'amount_in_cents', label: t('KANBAN.AMOUNT') },
  { value: 'priority_level', label: t('KANBAN.PRIORITY') },
  { value: 'assignee_id', label: t('KANBAN.ASSIGNEE') },
];

const updateFieldOptions = computed(() => [
  { value: 'priority_level', label: t('KANBAN.PRIORITY') },
  { value: 'amount_in_cents', label: t('KANBAN.AMOUNT') },
  { value: 'assignee_id', label: t('KANBAN.ASSIGNEE') },
  ...props.customFieldDefinitions.map(definition => ({
    value: `custom_field_${definition.id}`,
    label: definition.name,
  })),
]);

// Todas as etapas de todos os funis: a ação de mover pode levar o card
// para outro funil (ex.: repescagem).
const allPipelines = computed(() => store.getters['kanban/getPipelines']);

const blankTriggerConfig = () => ({
  stage_id: '',
  days: 7,
  field: 'amount_in_cents',
  status: '',
});

const blankAction = type => {
  switch (type) {
    case 'move_to_stage':
      return { type, stage_id: props.stages[0]?.id || '' };
    case 'change_status':
      return { type, status: 'won', lost_reason: '' };
    case 'update_field':
      return { type, field: 'priority_level', value: '' };
    case 'send_message':
      return { type, message: '', ai_prompt: '', use_ai: false };
    case 'call_webhook':
      return { type, url: '' };
    case 'create_task':
      return { type, title: '', due_in_days: 1 };
    default:
      return { type };
  }
};

const blankForm = () => ({
  id: null,
  name: '',
  enabled: true,
  trigger: 'deal_moved_to_stage',
  trigger_config: blankTriggerConfig(),
  conditions: [],
  actions: [blankAction('move_to_stage')],
});

const form = ref(blankForm());

const initForm = () => {
  if (props.rule) {
    const source = JSON.parse(JSON.stringify(props.rule));
    form.value = {
      id: source.id,
      name: source.name || '',
      enabled: source.enabled !== false,
      trigger: source.trigger || 'deal_moved_to_stage',
      trigger_config: {
        ...blankTriggerConfig(),
        ...(source.trigger_config || {}),
      },
      conditions: (source.conditions || []).map(condition => ({ ...condition })),
      actions: (source.actions || []).map(action => ({
        ...blankAction(action.type),
        ...action,
        use_ai: Boolean(action.ai_prompt),
      })),
    };
    return;
  }
  if (props.preset) {
    const preset = JSON.parse(JSON.stringify(props.preset));
    form.value = {
      ...blankForm(),
      ...preset,
      trigger_config: {
        ...blankTriggerConfig(),
        ...(preset.trigger_config || {}),
      },
      actions: (preset.actions || []).map(action => ({
        ...blankAction(action.type),
        ...action,
        use_ai: Boolean(action.ai_prompt),
      })),
    };
  }
};

onMounted(async () => {
  initForm();
  dialogRef.value?.open?.();
  try {
    const { data } = await DealLostReasonsAPI.get({ active: true });
    lostReasonNames.value = (data.payload || []).map(reason => reason.name);
  } catch {
    // Mantém os padrões enquanto o cadastro não responde.
  }
});

// Variáveis da mensagem (mesmas da automação de etapa).
const fieldSlug = name =>
  name
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '');

const variables = computed(() => [
  ...[
    'contato.nome',
    'negocio.titulo',
    'negocio.valor',
    'etapa.nome',
    'funil.nome',
    'agente.nome',
  ].map(key => ({ key, label: `{{${key}}}` })),
  ...props.customFieldDefinitions.map(definition => ({
    key: `campo.${fieldSlug(definition.name)}`,
    label: definition.name,
  })),
]);

const textareaRefs = ref({});
const setTextareaRef = (key, el) => {
  if (el) textareaRefs.value[key] = el;
};

const insertVariable = (actionIndex, target, variable) => {
  const action = form.value.actions[actionIndex];
  if (!action) return;
  const text = `{{${variable}}}`;
  const current = action[target] || '';
  const textarea = textareaRefs.value[`${actionIndex}-${target}`];
  if (!textarea) {
    action[target] = `${current}${text}`;
    return;
  }
  const start = textarea.selectionStart ?? current.length;
  const end = textarea.selectionEnd ?? current.length;
  action[target] = `${current.slice(0, start)}${text}${current.slice(end)}`;
  nextTick(() => {
    textarea.focus();
    textarea.setSelectionRange(start + text.length, start + text.length);
  });
};

const onTriggerChange = () => {
  form.value.trigger_config = blankTriggerConfig();
};

const addCondition = () => {
  form.value.conditions.push({
    field: 'stage_id',
    operator: 'eq',
    value: props.stages[0]?.id || '',
  });
};

const updateCondition = (index, condition) => {
  form.value.conditions[index] = condition;
};

const removeCondition = index => {
  form.value.conditions.splice(index, 1);
};

const addAction = () => {
  form.value.actions.push(blankAction('move_to_stage'));
};

const removeAction = index => {
  form.value.actions.splice(index, 1);
};

const onActionTypeChange = index => {
  const type = form.value.actions[index].type;
  form.value.actions[index] = blankAction(type);
};

const customFieldDefinitionFor = action => {
  const id = String(action.field || '').replace('custom_field_', '');
  return props.customFieldDefinitions.find(
    definition => String(definition.id) === id
  );
};

const buildTriggerConfig = () => {
  const config = form.value.trigger_config;
  switch (form.value.trigger) {
    case 'deal_moved_to_stage':
      return config.stage_id ? { stage_id: Number(config.stage_id) } : {};
    case 'deal_stalled':
      return { days: Number(config.days) || 1 };
    case 'deal_status_changed':
      return config.status ? { status: config.status } : {};
    case 'field_changed':
      return { field: config.field };
    default:
      return {};
  }
};

const cleanAction = action => {
  const clean = { type: action.type };
  switch (action.type) {
    case 'move_to_stage':
      clean.stage_id = Number(action.stage_id);
      break;
    case 'change_status':
      clean.status = action.status;
      if (action.status === 'lost') clean.lost_reason = action.lost_reason || '';
      break;
    case 'update_field':
      clean.field = action.field;
      clean.value = action.value;
      break;
    case 'send_message':
      clean.message = action.use_ai ? '' : (action.message || '').trim();
      clean.ai_prompt = action.use_ai ? (action.ai_prompt || '').trim() : '';
      break;
    case 'call_webhook':
      clean.url = (action.url || '').trim();
      break;
    case 'create_task':
      clean.title = (action.title || '').trim();
      clean.due_in_days = Number(action.due_in_days) || 0;
      break;
    default:
      break;
  }
  return clean;
};

const validate = () => {
  if (!form.value.name.trim()) return false;
  if (form.value.actions.length === 0) return false;
  if (
    form.value.trigger === 'deal_stalled' &&
    Number(form.value.trigger_config.days) < 1
  ) {
    return false;
  }
  return form.value.actions.every(action => {
    switch (action.type) {
      case 'move_to_stage':
        return Boolean(action.stage_id);
      case 'change_status':
        return Boolean(action.status);
      case 'update_field':
        return Boolean(action.field) && action.value !== '' && action.value !== null && action.value !== undefined;
      case 'send_message':
        return Boolean(
          action.use_ai ? (action.ai_prompt || '').trim() : (action.message || '').trim()
        );
      case 'call_webhook':
        return Boolean((action.url || '').trim());
      case 'create_task':
        return Boolean((action.title || '').trim());
      default:
        return true;
    }
  });
};

const saveRule = async () => {
  if (!validate()) {
    useAlert(t('KANBAN.AUTOMATION_RULE_SAVE_ERROR'));
    return;
  }
  isSaving.value = true;
  try {
    const payload = {
      name: form.value.name.trim(),
      enabled: form.value.enabled,
      trigger: form.value.trigger,
      trigger_config: buildTriggerConfig(),
      conditions: form.value.conditions.map(condition => ({
        field: condition.field,
        operator: condition.operator,
        value: condition.value,
      })),
      actions: form.value.actions.map(cleanAction),
    };
    if (form.value.id) {
      await store.dispatch('kanban/updatePipelineAutomation', {
        pipelineId: props.pipeline.id,
        id: form.value.id,
        ...payload,
      });
    } else {
      await store.dispatch('kanban/createPipelineAutomation', {
        pipelineId: props.pipeline.id,
        ...payload,
      });
    }
    emit('saved');
  } catch (error) {
    useAlert(error.message || t('KANBAN.AUTOMATION_RULE_SAVE_ERROR'));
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
    :title="t('KANBAN.AUTOMATION_RULES')"
    :show-confirm-button="false"
    @close="$emit('close')"
  >
    <div class="flex max-h-[70dvh] flex-col gap-6 overflow-y-auto pr-1">
      <div class="flex flex-col gap-3">
        <div class="flex items-center justify-between gap-2">
          <Input
            v-model="form.name"
            class="flex-1"
            :label="t('KANBAN.AUTOMATION_RULE_NAME')"
            :placeholder="t('KANBAN.AUTOMATION_RULE_NAME_PLACEHOLDER')"
          />
          <label class="flex shrink-0 items-center gap-2 pt-5 text-sm text-slate-700 dark:text-slate-200">
            <Switch v-model="form.enabled" />
            {{
              form.enabled
                ? t('KANBAN.AUTOMATION_RULE_ENABLED')
                : t('KANBAN.AUTOMATION_RULE_DISABLED')
            }}
          </label>
        </div>
        <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
          {{ t('KANBAN.AUTOMATION_RULE_TRIGGER') }}
          <select
            v-model="form.trigger"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            @change="onTriggerChange"
          >
            <option
              v-for="trigger in triggerOptions"
              :key="trigger"
              :value="trigger"
            >
              {{ t(`KANBAN.AUTOMATION_RULE_TRIGGER_${trigger.toUpperCase()}`) }}
            </option>
          </select>
        </label>
        <label
          v-if="form.trigger === 'deal_moved_to_stage'"
          class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
        >
          {{ t('KANBAN.AUTOMATION_RULE_TRIGGER_STAGE') }}
          <select
            v-model="form.trigger_config.stage_id"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          >
            <option value="">
              {{ t('KANBAN.AUTOMATION_RULE_TRIGGER_ANY_STAGE') }}
            </option>
            <option
              v-for="stage in stages"
              :key="stage.id"
              :value="stage.id"
            >
              {{ stage.name }}
            </option>
          </select>
        </label>
        <label
          v-if="form.trigger === 'deal_stalled'"
          class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
        >
          {{ t('KANBAN.AUTOMATION_RULE_TRIGGER_DAYS') }}
          <input
            v-model.number="form.trigger_config.days"
            type="number"
            min="1"
            class="w-24 rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          />
        </label>
        <label
          v-if="form.trigger === 'deal_status_changed'"
          class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
        >
          {{ t('KANBAN.AUTOMATION_RULE_TRIGGER_STATUS') }}
          <select
            v-model="form.trigger_config.status"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          >
            <option value="">
              {{ t('KANBAN.STATUS_ALL') }}
            </option>
            <option
              v-for="option in statusOptions"
              :key="option.value"
              :value="option.value"
            >
              {{ t(option.label) }}
            </option>
          </select>
        </label>
        <label
          v-if="form.trigger === 'field_changed'"
          class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
        >
          {{ t('KANBAN.AUTOMATION_RULE_TRIGGER_FIELD') }}
          <select
            v-model="form.trigger_config.field"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          >
            <option
              v-for="option in fieldChangedOptions"
              :key="option.value"
              :value="option.value"
            >
              {{ t(option.label) }}
            </option>
          </select>
        </label>
      </div>

      <section class="flex flex-col gap-3 border-t border-slate-200 pt-4 dark:border-slate-700">
        <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.AUTOMATION_RULE_CONDITIONS') }}
        </h3>
        <p class="text-xs text-slate-500 dark:text-slate-400">
          {{ t('KANBAN.AUTOMATION_RULE_CONDITIONS_HELP') }}
        </p>
        <KanbanConditionRow
          v-for="(condition, index) in form.conditions"
          :key="index"
          :condition="condition"
          :stages="stages"
          :agents="agents"
          @update="updateCondition(index, $event)"
          @remove="removeCondition(index)"
        />
        <div>
          <button
            type="button"
            class="rounded-lg border border-slate-300 px-3 py-1.5 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:text-slate-200 dark:hover:bg-slate-700"
            @click="addCondition"
          >
            {{ t('KANBAN.AUTOMATION_RULE_CONDITION_ADD') }}
          </button>
        </div>
      </section>

      <section class="flex flex-col gap-3 border-t border-slate-200 pt-4 dark:border-slate-700">
        <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.AUTOMATION_RULE_ACTIONS') }}
        </h3>
        <p class="text-xs text-slate-500 dark:text-slate-400">
          {{ t('KANBAN.AUTOMATION_RULE_ACTIONS_HELP') }}
        </p>
        <div
          v-for="(action, index) in form.actions"
          :key="index"
          class="flex flex-col gap-2 rounded-lg border border-slate-200 p-3 dark:border-slate-700"
        >
          <div class="flex items-center gap-2">
            <select
              v-model="action.type"
              class="min-w-0 flex-1 rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              :aria-label="t('KANBAN.AUTOMATION_RULE_ACTION_TYPE')"
              @change="onActionTypeChange(index)"
            >
              <option
                v-for="type in actionTypes"
                :key="type"
                :value="type"
              >
                {{ t(`KANBAN.AUTOMATION_RULE_ACTION_${type.toUpperCase()}`) }}
              </option>
            </select>
            <button
              type="button"
              :disabled="form.actions.length <= 1"
              class="shrink-0 rounded px-2 py-1 text-xs font-medium text-red-600 hover:bg-red-50 disabled:opacity-30 dark:text-red-400 dark:hover:bg-red-900/30"
              @click="removeAction(index)"
            >
              {{ t('KANBAN.DELETE') }}
            </button>
          </div>

          <label
            v-if="action.type === 'move_to_stage'"
            class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
          >
            {{ t('KANBAN.AUTOMATION_RULE_ACTION_STAGE') }}
            <select
              v-model="action.stage_id"
              class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            >
              <optgroup
                v-for="group in allPipelines"
                :key="group.id"
                :label="group.name"
              >
                <option
                  v-for="stage in group.stages || []"
                  :key="stage.id"
                  :value="stage.id"
                >
                  {{ stage.name }}
                </option>
              </optgroup>
            </select>
          </label>

          <template v-if="action.type === 'change_status'">
            <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
              {{ t('KANBAN.AUTOMATION_RULE_ACTION_STATUS') }}
              <select
                v-model="action.status"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option
                  v-for="option in statusOptions"
                  :key="option.value"
                  :value="option.value"
                >
                  {{ t(option.label) }}
                </option>
              </select>
            </label>
            <label
              v-if="action.status === 'lost'"
              class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
            >
              {{ t('KANBAN.AUTOMATION_RULE_ACTION_LOST_REASON') }}
              <select
                v-model="action.lost_reason"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option value="">
                  {{ t('KANBAN.LOST_REASON_PLACEHOLDER') }}
                </option>
                <option
                  v-for="reason in LOST_REASON_OPTIONS"
                  :key="reason"
                  :value="reason"
                >
                  {{ reason }}
                </option>
              </select>
            </label>
          </template>

          <template v-if="action.type === 'update_field'">
            <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
              {{ t('KANBAN.AUTOMATION_RULE_ACTION_FIELD') }}
              <select
                v-model="action.field"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option
                  v-for="option in updateFieldOptions"
                  :key="option.value"
                  :value="option.value"
                >
                  {{ option.label }}
                </option>
              </select>
            </label>
            <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
              {{ t('KANBAN.AUTOMATION_RULE_ACTION_VALUE') }}
              <select
                v-if="action.field === 'priority_level'"
                v-model="action.value"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option
                  v-for="option in priorityOptions"
                  :key="option.value"
                  :value="option.value"
                >
                  {{ t(option.label) }}
                </option>
              </select>
              <input
                v-else-if="action.field === 'amount_in_cents'"
                v-model="action.value"
                type="number"
                min="0"
                step="0.01"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              />
              <select
                v-else-if="action.field === 'assignee_id'"
                v-model="action.value"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option value="none">
                  {{ t('KANBAN.AUTOMATION_RULE_CONDITION_VALUE_NONE') }}
                </option>
                <option
                  v-for="agent in agents"
                  :key="agent.id"
                  :value="agent.id"
                >
                  {{ agent.name }}
                </option>
              </select>
              <input
                v-else-if="customFieldDefinitionFor(action)?.field_type === 'date'"
                v-model="action.value"
                type="date"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              />
              <input
                v-else-if="['number', 'currency'].includes(customFieldDefinitionFor(action)?.field_type)"
                v-model="action.value"
                type="number"
                step="0.01"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              />
              <input
                v-else
                v-model="action.value"
                type="text"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              />
            </label>
          </template>

          <template v-if="action.type === 'send_message'">
            <label class="flex items-center gap-2 text-sm text-slate-700 dark:text-slate-200">
              <input
                v-model="action.use_ai"
                type="checkbox"
                class="size-4 accent-woot-500"
              />
              {{ t('KANBAN.AUTOMATION_RULE_ACTION_AI_PROMPT') }}
            </label>
            <p
              v-if="action.use_ai"
              class="text-xs text-slate-500 dark:text-slate-400"
            >
              {{ t('KANBAN.AUTOMATION_RULE_ACTION_AI_PROMPT_HELP') }}
            </p>
            <template v-if="action.use_ai">
              <textarea
                :ref="el => setTextareaRef(`${index}-ai_prompt`, el)"
                v-model="action.ai_prompt"
                rows="3"
                class="w-full rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
                :placeholder="t('KANBAN.AUTOMATION_RULE_ACTION_AI_PROMPT_PLACEHOLDER')"
              />
              <div class="flex flex-wrap gap-1.5">
                <button
                  v-for="variable in variables"
                  :key="variable.key"
                  type="button"
                  class="rounded-full border border-slate-300 px-2 py-1 text-xs text-slate-700 hover:bg-slate-100 dark:border-slate-600 dark:text-slate-200 dark:hover:bg-slate-700"
                  :title="`{{${variable.key}}}`"
                  @click="insertVariable(index, 'ai_prompt', variable.key)"
                >
                  {{ variable.label }}
                </button>
              </div>
            </template>
            <template v-else>
              <textarea
                :ref="el => setTextareaRef(`${index}-message`, el)"
                v-model="action.message"
                rows="3"
                class="w-full rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
                :placeholder="t('KANBAN.AUTOMATION_RULE_ACTION_MESSAGE_PLACEHOLDER')"
              />
              <div class="flex flex-wrap gap-1.5">
                <button
                  v-for="variable in variables"
                  :key="variable.key"
                  type="button"
                  class="rounded-full border border-slate-300 px-2 py-1 text-xs text-slate-700 hover:bg-slate-100 dark:border-slate-600 dark:text-slate-200 dark:hover:bg-slate-700"
                  :title="`{{${variable.key}}}`"
                  @click="insertVariable(index, 'message', variable.key)"
                >
                  {{ variable.label }}
                </button>
              </div>
            </template>
          </template>

          <label
            v-if="action.type === 'call_webhook'"
            class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
          >
            {{ t('KANBAN.AUTOMATION_RULE_ACTION_WEBHOOK_URL') }}
            <input
              v-model="action.url"
              type="url"
              class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              :placeholder="t('KANBAN.AUTOMATION_RULE_ACTION_WEBHOOK_URL_PLACEHOLDER')"
            />
          </label>

          <template v-if="action.type === 'create_task'">
            <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
              {{ t('KANBAN.AUTOMATION_RULE_ACTION_TASK_TITLE') }}
              <input
                v-model="action.title"
                type="text"
                class="rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              />
            </label>
            <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
              {{ t('KANBAN.AUTOMATION_RULE_ACTION_TASK_DUE_DAYS') }}
              <input
                v-model.number="action.due_in_days"
                type="number"
                min="0"
                class="w-24 rounded-lg border border-slate-300 px-2 py-1.5 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              />
            </label>
          </template>

          <p
            v-if="action.type === 'notify_assignee'"
            class="text-xs text-slate-500 dark:text-slate-400"
          >
            {{ t('KANBAN.AUTOMATION_RULE_ACTION_NOTIFY_ASSIGNEE') }}
          </p>
        </div>
        <div>
          <button
            type="button"
            class="rounded-lg border border-slate-300 px-3 py-1.5 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:text-slate-200 dark:hover:bg-slate-700"
            @click="addAction"
          >
            {{ t('KANBAN.AUTOMATION_RULE_ACTION_ADD') }}
          </button>
        </div>
      </section>

      <div>
        <button
          type="button"
          :disabled="isSaving"
          class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
          @click="saveRule"
        >
          {{ t('KANBAN.SAVE') }}
        </button>
      </div>
    </div>
  </Dialog>
</template>
