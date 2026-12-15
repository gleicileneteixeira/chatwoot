<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store.js';

// Filtros básicos da busca avançada, por tipo: contato (campo),
// negócio (funil/etapa/status/responsável) e tarefa (situação e
// vencimento). Na aba "todos" aparecem todos; nas abas de um tipo,
// só os daquele tipo. No celular cada filtro ocupa a linha toda.
const props = defineProps({
  tab: {
    type: String,
    default: 'all',
  },
  hideClear: { type: Boolean, default: false },
});

const emit = defineEmits(['change']);

const filters = defineModel('filters', {
  type: Object,
  default: () => ({}),
});

const { t } = useI18n();
const store = useStore();
const pipelines = useMapGetter('kanban/getPipelines');
const agents = useMapGetter('agents/getAgents');

const stages = computed(() =>
  filters.value.pipeline_id
    ? store.getters['kanban/getStages'](filters.value.pipeline_id)
    : []
);

const showContactFilters = computed(() =>
  ['all', 'contacts'].includes(props.tab)
);
const showDealFilters = computed(() => ['all', 'deals'].includes(props.tab));
const showTaskFilters = computed(() => ['all', 'tasks'].includes(props.tab));

const hasActiveFilters = computed(() =>
  Object.values(filters.value).some(value => value !== '' && value != null)
);

const update = (key, value) => {
  const next = { ...filters.value, [key]: value };
  // Trocar de funil limpa a etapa: etapa de outro funil não vale aqui.
  if (key === 'pipeline_id') next.stage_id = '';
  filters.value = next;
  emit('change');
};

const clearFilters = () => {
  filters.value = {
    contact_field: '',
    pipeline_id: '',
    stage_id: '',
    deal_status: '',
    assignee_id: '',
    task_status: '',
    due_from: '',
    due_to: '',
  };
  emit('change');
};

const selectClass = [
  'h-9 w-full rounded-lg border border-n-strong bg-n-solid-1 px-2',
  'text-sm text-n-slate-12 dark:bg-n-solid-2',
].join(' ');
const labelClass = 'flex flex-col gap-1 text-xs font-medium text-n-slate-11';
</script>

<template>
  <div
    v-if="showContactFilters || showDealFilters || showTaskFilters"
    class="flex flex-wrap items-end gap-2 pb-1"
  >
    <label v-if="showContactFilters" :class="labelClass" class="w-full sm:w-44">
      {{ t('SEARCH.ADVANCED.CONTACT_FIELD') }}
      <select
        :value="filters.contact_field || ''"
        :class="selectClass"
        @change="update('contact_field', $event.target.value)"
      >
        <option value="">{{ t('SEARCH.ADVANCED.ALL_FIELDS') }}</option>
        <option value="name">{{ t('SEARCH.ADVANCED.FIELD_NAME') }}</option>
        <option value="email">{{ t('SEARCH.ADVANCED.FIELD_EMAIL') }}</option>
        <option value="phone">{{ t('SEARCH.ADVANCED.FIELD_PHONE') }}</option>
      </select>
    </label>

    <template v-if="showDealFilters">
      <label :class="labelClass" class="w-full sm:w-44">
        {{ t('SEARCH.ADVANCED.PIPELINE') }}
        <select
          :value="filters.pipeline_id || ''"
          :class="selectClass"
          @change="update('pipeline_id', $event.target.value)"
        >
          <option value="">{{ t('SEARCH.ADVANCED.ALL_PIPELINES') }}</option>
          <option
            v-for="pipeline in pipelines"
            :key="pipeline.id"
            :value="pipeline.id"
          >
            {{ pipeline.name }}
          </option>
        </select>
      </label>
      <label :class="labelClass" class="w-full sm:w-44">
        {{ t('SEARCH.ADVANCED.STAGE') }}
        <select
          :value="filters.stage_id || ''"
          :class="selectClass"
          :disabled="!filters.pipeline_id"
          @change="update('stage_id', $event.target.value)"
        >
          <option value="">{{ t('SEARCH.ADVANCED.ALL_STAGES') }}</option>
          <option v-for="stage in stages" :key="stage.id" :value="stage.id">
            {{ stage.name }}
          </option>
        </select>
      </label>
      <label :class="labelClass" class="w-full sm:w-40">
        {{ t('SEARCH.ADVANCED.DEAL_STATUS') }}
        <select
          :value="filters.deal_status || ''"
          :class="selectClass"
          @change="update('deal_status', $event.target.value)"
        >
          <option value="">{{ t('SEARCH.ADVANCED.ALL_STATUSES') }}</option>
          <option value="open">{{ t('KANBAN.STATUS_OPEN') }}</option>
          <option value="won">{{ t('KANBAN.STATUS_WON') }}</option>
          <option value="lost">{{ t('KANBAN.STATUS_LOST') }}</option>
        </select>
      </label>
      <label :class="labelClass" class="w-full sm:w-44">
        {{ t('KANBAN.ASSIGNEE') }}
        <select
          :value="filters.assignee_id || ''"
          :class="selectClass"
          @change="update('assignee_id', $event.target.value)"
        >
          <option value="">{{ t('SEARCH.ADVANCED.ALL_ASSIGNEES') }}</option>
          <option value="mine">{{ t('SEARCH.ADVANCED.ASSIGNEE_MINE') }}</option>
          <option value="none">{{ t('KANBAN.ASSIGNEE_NONE') }}</option>
          <option v-for="agent in agents" :key="agent.id" :value="agent.id">
            {{ agent.name }}
          </option>
        </select>
      </label>
    </template>

    <template v-if="showTaskFilters">
      <label :class="labelClass" class="w-full sm:w-40">
        {{ t('SEARCH.ADVANCED.TASK_STATUS') }}
        <select
          :value="filters.task_status || ''"
          :class="selectClass"
          @change="update('task_status', $event.target.value)"
        >
          <option value="">{{ t('SEARCH.ADVANCED.ALL_STATUSES') }}</option>
          <option value="pending">
            {{ t('SEARCH.ADVANCED.TASK_PENDING') }}
          </option>
          <option value="overdue">
            {{ t('SEARCH.ADVANCED.TASK_OVERDUE') }}
          </option>
          <option value="done">{{ t('SEARCH.ADVANCED.TASK_DONE') }}</option>
        </select>
      </label>
      <label :class="labelClass" class="w-[calc(50%-0.25rem)] sm:w-40">
        {{ t('SEARCH.ADVANCED.DUE_FROM') }}
        <input
          type="date"
          :value="filters.due_from || ''"
          :class="selectClass"
          @change="update('due_from', $event.target.value)"
        />
      </label>
      <label :class="labelClass" class="w-[calc(50%-0.25rem)] sm:w-40">
        {{ t('SEARCH.ADVANCED.DUE_TO') }}
        <input
          type="date"
          :value="filters.due_to || ''"
          :class="selectClass"
          @change="update('due_to', $event.target.value)"
        />
      </label>
    </template>

    <button
      v-if="hasActiveFilters && !hideClear"
      type="button"
      class="h-9 rounded-lg px-3 text-sm font-medium text-n-slate-11 hover:bg-n-alpha-2"
      @click="clearFilters"
    >
      {{ t('SEARCH.ADVANCED.CLEAR_FILTERS') }}
    </button>
  </div>
</template>
