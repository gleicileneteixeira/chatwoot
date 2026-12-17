<script setup>
import { ref, onMounted } from 'vue';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ConversationFlowsAPI from 'dashboard/api/conversationFlows';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

const router = useRouter();
const { t } = useI18n();

const flows = ref([]);
const loading = ref(false);
const loadError = ref('');
const importInput = ref(null);
const importMessage = ref('');
const importWarnings = ref([]);
const importError = ref('');
const creatingTemplate = ref('');

const errorDetail = error => {
  const data = error?.response?.data;
  return data?.detail || data?.error || data?.message || error?.message || '';
};

const loadFlows = async () => {
  loading.value = true;
  loadError.value = '';
  try {
    const { data } = await ConversationFlowsAPI.get();
    flows.value = data.payload || data || [];
  } catch (error) {
    // Erro visível na tela, com o registro do que aconteceu — nunca
    // lista vazia silenciosa parecendo que não há fluxo nenhum.
    loadError.value = `${t('CONVERSATION_FLOW.LIST.LOAD_ERROR')} ${errorDetail(error)}`.trim();
  } finally {
    loading.value = false;
  }
};

const openFlow = flow => {
  router.push({ name: 'flows_edit', params: { id: flow.id } });
};

const newFlow = () => {
  router.push({ name: 'flows_new' });
};

const toggleActive = async flow => {
  try {
    await ConversationFlowsAPI.update(flow.id, { active: !flow.active });
    flow.active = !flow.active;
  } catch {
    useAlert(t('CONVERSATION_FLOW.LIST.SAVE_ERROR'));
  }
};

const deleteFlow = async flow => {
  if (!window.confirm(t('CONVERSATION_FLOW.LIST.DELETE_CONFIRM', { name: flow.name }))) return;
  try {
    await ConversationFlowsAPI.delete(flow.id);
    useAlert(t('CONVERSATION_FLOW.LIST.DELETE_SUCCESS'));
    flows.value = flows.value.filter(f => f.id !== flow.id);
  } catch {
    useAlert(t('CONVERSATION_FLOW.LIST.DELETE_ERROR'));
  }
};

const downloadJson = (payload, name) => {
  const blob = new Blob([JSON.stringify(payload, null, 2)], { type: 'application/json' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = `${(name || 'fluxo').replace(/[^\w-]+/g, '-').toLowerCase()}.json`;
  link.click();
  URL.revokeObjectURL(url);
};

const exportFlow = async flow => {
  importError.value = '';
  try {
    const { data } = await ConversationFlowsAPI.exportFlow(flow.id);
    downloadJson(data.payload || data, flow.name);
  } catch (error) {
    importError.value = `${t('CONVERSATION_FLOW.LIST.EXPORT_ERROR')} ${errorDetail(error)}`.trim();
  }
};

const onImportFile = async event => {
  const file = event.target.files?.[0];
  event.target.value = '';
  if (!file) return;
  importMessage.value = '';
  importWarnings.value = [];
  importError.value = '';
  let parsed;
  try {
    parsed = JSON.parse(await file.text());
  } catch {
    importError.value = t('CONVERSATION_FLOW.LIST.IMPORT_INVALID');
    return;
  }
  const flowData = parsed?.payload || parsed;
  if (!flowData || typeof flowData !== 'object' || Array.isArray(flowData)) {
    importError.value = t('CONVERSATION_FLOW.LIST.IMPORT_INVALID');
    return;
  }
  try {
    const { data } = await ConversationFlowsAPI.importFlow(flowData);
    const payload = data.payload || data;
    importWarnings.value = payload.warnings || [];
    const imported = payload.flows?.length ? payload.flows : [payload.flow].filter(Boolean);
    importMessage.value = imported.length > 1
      ? t('CONVERSATION_FLOW.LIST.IMPORT_SUCCESS_MANY', {
        count: imported.length,
        names: imported.map(flow => flow.name).join(', '),
      })
      : t('CONVERSATION_FLOW.LIST.IMPORT_SUCCESS', {
        name: payload.flow?.name || flowData.flow?.name || flowData.name || file.name,
      });
    await loadFlows();
  } catch (error) {
    importError.value = `${t('CONVERSATION_FLOW.LIST.IMPORT_ERROR')} ${errorDetail(error)}`.trim();
  }
};

// Modelos pré-prontos: usar cria uma cópia INATIVA e editável pela
// API que já existe (create com steps_attributes) e abre no
// construtor. As ligações (next/true/false, casos do switch e o
// destino do tempo esgotado) apontam para o índice do bloco no
// modelo; como os ids só existem depois de criar, gravamos de novo
// com os ids reais, igual ao salvar do construtor.
const captureConfig = field => ({
  field, timeout_minutes: 0, timeout_action: 'resolve',
  timeout_message: '', timeout_next_step_id: '',
});
const buttonsConfig = (text, titles, field) => ({
  text, options: titles.map(title => ({ title })), wait_reply: true, field,
  timeout_minutes: 0, timeout_action: 'resolve', timeout_message: '',
  timeout_next_step_id: '',
});
const aiConfig = () => ({
  agent_name: t('CONVERSATION_FLOW.TEMPLATES.HYBRID_AI_NAME'),
  prompt: t('CONVERSATION_FLOW.TEMPLATES.HYBRID_AI_PROMPT'),
  limits: t('CONVERSATION_FLOW.TEMPLATES.HYBRID_AI_LIMITS'),
  model: '', exclude_stage_id: '', exclude_lead_column_id: '',
  stop_keyword: t('CONVERSATION_FLOW.TEMPLATES.AGENT_WORD'), transfer_agent_id: '', transfer_team_id: '',
});

const flowTemplates = () => [
  {
    key: 'welcome',
    icon: 'i-lucide-message-square-text',
    name: t('CONVERSATION_FLOW.LIST.TEMPLATE_WELCOME_NAME'),
    description: t('CONVERSATION_FLOW.LIST.TEMPLATE_WELCOME_DESC'),
    trigger_type: 'conversation_created',
    trigger_config: { keywords: [], exit_keywords: t('CONVERSATION_FLOW.TEMPLATES.EXIT_KEYWORDS_CSV').split(',') },
    steps: [
      { block_type: 'start', config: {} },
      { block_type: 'send_buttons', config: buttonsConfig(
        t('CONVERSATION_FLOW.TEMPLATES.WELCOME_MENU_TEXT'),
        [t('CONVERSATION_FLOW.TEMPLATES.WELCOME_OPT_PRICES'),
         t('CONVERSATION_FLOW.TEMPLATES.WELCOME_OPT_AGENT'),
         t('CONVERSATION_FLOW.TEMPLATES.WELCOME_OPT_CLIENT')], 'escolha') },
      { block_type: 'condition', trueIndex: 3, falseIndex: 5,
        config: { source: 'variable', field: 'escolha', operator: 'contains', value: t('CONVERSATION_FLOW.TEMPLATES.AGENT_WORD') } },
      { block_type: 'add_labels', config: { labels: [t('CONVERSATION_FLOW.TEMPLATES.WELCOME_AGENT_LABEL')] } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.WELCOME_AGENT_TEXT'), no_next: true } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.WELCOME_NEXT_TEXT'), no_next: true } },
    ],
  },
  {
    key: 'qualification',
    icon: 'i-lucide-user-check',
    name: t('CONVERSATION_FLOW.LIST.TEMPLATE_QUALIFICATION_NAME'),
    description: t('CONVERSATION_FLOW.LIST.TEMPLATE_QUALIFICATION_DESC'),
    trigger_type: 'conversation_created',
    trigger_config: { keywords: [], exit_keywords: t('CONVERSATION_FLOW.TEMPLATES.EXIT_KEYWORDS_CSV').split(',') },
    steps: [
      { block_type: 'start', config: {} },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.QUAL_ASK_NAME') } },
      { block_type: 'capture_input', config: captureConfig('nome_informado') },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.QUAL_ASK_INTEREST') } },
      { block_type: 'capture_input', config: captureConfig('interesse') },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.QUAL_ASK_BUDGET') } },
      { block_type: 'capture_input', config: captureConfig('investimento') },
      { block_type: 'add_labels', config: { labels: [t('CONVERSATION_FLOW.TEMPLATES.QUAL_LABEL')] } },
      { block_type: 'send_private_note', config: { text: t('CONVERSATION_FLOW.TEMPLATES.QUAL_NOTE') } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.QUAL_THANKS'), no_next: true } },
    ],
  },
  {
    key: 'after_hours',
    icon: 'i-lucide-moon',
    name: t('CONVERSATION_FLOW.LIST.TEMPLATE_AFTER_HOURS_NAME'),
    description: t('CONVERSATION_FLOW.LIST.TEMPLATE_AFTER_HOURS_DESC'),
    trigger_type: 'message_received',
    trigger_config: { keywords: [], exit_keywords: t('CONVERSATION_FLOW.TEMPLATES.EXIT_KEYWORDS_CSV').split(',') },
    steps: [
      { block_type: 'start', config: {} },
      { block_type: 'condition', trueIndex: 3, falseIndex: 2,
        config: { source: 'current_time', field: '', operator: 'greater_than_or_equal', value: '18:00' } },
      { block_type: 'condition', trueIndex: 3, falseIndex: 8,
        config: { source: 'current_time', field: '', operator: 'less_than', value: '08:00' } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.AFTER_TEXT') } },
      { block_type: 'capture_input', config: captureConfig('recado') },
      { block_type: 'send_private_note', config: { text: t('CONVERSATION_FLOW.TEMPLATES.AFTER_NOTE') } },
      { block_type: 'add_labels', config: { labels: [t('CONVERSATION_FLOW.TEMPLATES.AFTER_LABEL')] } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.AFTER_THANKS'), no_next: true } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.AFTER_OPEN_TEXT'), no_next: true } },
    ],
  },
  {
    key: 'rescue',
    icon: 'i-lucide-life-buoy',
    name: t('CONVERSATION_FLOW.LIST.TEMPLATE_RESCUE_NAME'),
    description: t('CONVERSATION_FLOW.LIST.TEMPLATE_RESCUE_DESC'),
    trigger_type: 'conversation_created',
    trigger_config: { keywords: [], exit_keywords: t('CONVERSATION_FLOW.TEMPLATES.EXIT_KEYWORDS_CSV').split(',') },
    steps: [
      { block_type: 'start', config: {} },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.RESCUE_TEXT') } },
      { block_type: 'wait_reply', timeoutIndex: 4,
        config: { timeout_minutes: 120, timeout_action: 'go_to_step', timeout_message: '', timeout_next_step_id: '' } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.RESCUE_THANKS'), no_next: true } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.RESCUE_REMINDER') } },
      { block_type: 'add_labels', config: { labels: [t('CONVERSATION_FLOW.TEMPLATES.RESCUE_LABEL')], no_next: true } },
    ],
  },
  {
    key: 'satisfaction',
    icon: 'i-lucide-star',
    name: t('CONVERSATION_FLOW.LIST.TEMPLATE_SATISFACTION_NAME'),
    description: t('CONVERSATION_FLOW.LIST.TEMPLATE_SATISFACTION_DESC'),
    trigger_type: 'manual',
    trigger_config: { keywords: [], exit_keywords: [] },
    steps: [
      { block_type: 'start', config: {} },
      { block_type: 'send_list', config: buttonsConfig(
        t('CONVERSATION_FLOW.TEMPLATES.SAT_TEXT'),
        [t('CONVERSATION_FLOW.TEMPLATES.SAT_OPT_5'),
         t('CONVERSATION_FLOW.TEMPLATES.SAT_OPT_4'),
         t('CONVERSATION_FLOW.TEMPLATES.SAT_OPT_3'),
         t('CONVERSATION_FLOW.TEMPLATES.SAT_OPT_2'),
         t('CONVERSATION_FLOW.TEMPLATES.SAT_OPT_1')], 'nota') },
      { block_type: 'condition', trueIndex: 3, falseIndex: 5,
        config: { source: 'variable', field: 'nota', operator: 'greater_than_or_equal', value: '4' } },
      { block_type: 'add_labels', config: { labels: [t('CONVERSATION_FLOW.TEMPLATES.SAT_GOOD_LABEL')] } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.SAT_GOOD_TEXT'), no_next: true } },
      { block_type: 'add_labels', config: { labels: [t('CONVERSATION_FLOW.TEMPLATES.SAT_BAD_LABEL')] } },
      { block_type: 'send_private_note', config: { text: t('CONVERSATION_FLOW.TEMPLATES.SAT_BAD_NOTE') } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.SAT_BAD_TEXT'), no_next: true } },
    ],
  },
  {
    key: 'hybrid',
    icon: 'i-lucide-bot',
    name: t('CONVERSATION_FLOW.LIST.TEMPLATE_HYBRID_NAME'),
    description: t('CONVERSATION_FLOW.LIST.TEMPLATE_HYBRID_DESC'),
    trigger_type: 'message_received',
    trigger_config: {
      keywords: t('CONVERSATION_FLOW.TEMPLATES.ENTRY_KEYWORDS_CSV').split(','), keyword_operator: 'contains',
      exit_keywords: t('CONVERSATION_FLOW.TEMPLATES.EXIT_KEYWORDS_CSV').split(','),
    },
    steps: [
      { block_type: 'start', config: {} },
      { block_type: 'send_buttons', config: buttonsConfig(
        t('CONVERSATION_FLOW.TEMPLATES.HYBRID_MENU_TEXT'),
        [t('CONVERSATION_FLOW.TEMPLATES.HYBRID_OPT_QUESTION'),
         t('CONVERSATION_FLOW.TEMPLATES.HYBRID_OPT_PRICES'),
         t('CONVERSATION_FLOW.TEMPLATES.HYBRID_OPT_AGENT')], 'escolha') },
      { block_type: 'condition', trueIndex: 5, falseIndex: 3,
        config: { source: 'variable', field: 'escolha', operator: 'contains', value: t('CONVERSATION_FLOW.TEMPLATES.AGENT_WORD') } },
      { block_type: 'ai_agent', config: aiConfig() },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.HYBRID_AI_AFTER'), no_next: true } },
      { block_type: 'assign_team', config: { team_id: '' } },
      { block_type: 'send_private_note', config: { text: t('CONVERSATION_FLOW.TEMPLATES.HYBRID_HUMAN_NOTE') } },
      { block_type: 'add_labels', config: { labels: [t('CONVERSATION_FLOW.TEMPLATES.HYBRID_HUMAN_LABEL')] } },
      { block_type: 'send_text', config: { text: t('CONVERSATION_FLOW.TEMPLATES.HYBRID_HUMAN_TEXT'), no_next: true } },
    ],
  },
];

const uniqueFlowName = name => {
  const taken = new Set(flows.value.map(flow => flow.name));
  if (!taken.has(name)) return name;
  let suffix = 2;
  while (taken.has(`${name} (${suffix})`)) suffix += 1;
  return `${name} (${suffix})`;
};

const templateStepConfig = (step, index) => ({
  ...step.config,
  _x: 320,
  _y: 32 + index * 148,
});

const useTemplate = async template => {
  if (creatingTemplate.value) return;
  creatingTemplate.value = template.key;
  importError.value = '';
  try {
    const { data } = await ConversationFlowsAPI.create({
      name: uniqueFlowName(template.name),
      trigger_type: template.trigger_type,
      trigger_config: template.trigger_config,
      inbox_id: null,
      active: false,
      steps_attributes: template.steps.map((step, index) => ({
        block_type: step.block_type,
        position: index + 1,
        config: templateStepConfig(step, index),
      })),
    });
    const saved = data.payload || data;
    let savedSteps = saved.steps || [];
    if (savedSteps.length !== template.steps.length) {
      const { data: showData } = await ConversationFlowsAPI.show(saved.id);
      savedSteps = (showData.payload || showData).steps || [];
    }
    const ids = [...savedSteps]
      .sort((a, b) => a.position - b.position)
      .map(step => step.id);
    await ConversationFlowsAPI.update(saved.id, {
      steps_attributes: template.steps.map((step, index) => ({
        id: ids[index],
        block_type: step.block_type,
        position: index + 1,
        config: {
          ...templateStepConfig(step, index),
          ...(step.timeoutIndex !== undefined
            ? { timeout_next_step_id: ids[step.timeoutIndex] || null }
            : {}),
        },
        next_step_id: step.nextIndex !== undefined ? ids[step.nextIndex] || null : null,
        true_step_id: step.trueIndex !== undefined ? ids[step.trueIndex] || null : null,
        false_step_id: step.falseIndex !== undefined ? ids[step.falseIndex] || null : null,
      })),
    });
    router.push({ name: 'flows_edit', params: { id: saved.id } });
  } catch (error) {
    importError.value = `${t('CONVERSATION_FLOW.LIST.TEMPLATE_ERROR')} ${errorDetail(error)}`.trim();
    await loadFlows();
  } finally {
    creatingTemplate.value = '';
  }
};

const triggerLabel = flow =>
  t(`CONVERSATION_FLOW.TRIGGERS.${(flow.trigger_type || 'conversation_created').toUpperCase()}`);

const runsByFlow = ref({});
const openRunsId = ref(null);
const toggleRuns = async flow => {
  if (openRunsId.value === flow.id) {
    openRunsId.value = null;
    return;
  }
  openRunsId.value = flow.id;
  if (!runsByFlow.value[flow.id]) {
    try {
      const { data } = await ConversationFlowsAPI.runs(flow.id);
      runsByFlow.value[flow.id] = data.payload || [];
    } catch {
      runsByFlow.value[flow.id] = [];
      useAlert(t('CONVERSATION_FLOW.LIST.RUNS_ERROR'));
    }
  }
};
const runStatusLabel = status => t(`CONVERSATION_FLOW.RUN_STATUS.${status.toUpperCase()}`);

onMounted(loadFlows);
</script>

<template>
  <SettingsLayout>
    <BaseSettingsHeader
      :title="t('CONVERSATION_FLOW.LIST.TITLE')"
      :description="t('CONVERSATION_FLOW.LIST.DESCRIPTION')"
    >
      <template #actions>
        <div class="flex flex-wrap items-center gap-2">
          <input
            ref="importInput"
            type="file"
            accept=".json,application/json"
            class="hidden"
            @change="onImportFile"
          />
          <Button
            variant="secondary"
            :label="t('CONVERSATION_FLOW.LIST.IMPORT_JSON')"
            icon="i-lucide-upload"
            @click="importInput?.click()"
          />
          <Button :label="t('CONVERSATION_FLOW.LIST.NEW')" icon="i-lucide-plus" @click="newFlow" />
        </div>
      </template>
    </BaseSettingsHeader>

    <div
      v-if="importMessage || importWarnings.length"
      class="mb-3 rounded-xl border border-green-300 bg-green-50 px-4 py-3 text-sm text-green-800 dark:border-green-800 dark:bg-green-950 dark:text-green-200"
    >
      <p v-if="importMessage">{{ importMessage }}</p>
      <template v-if="importWarnings.length">
        <p class="mt-1 font-semibold">{{ t('CONVERSATION_FLOW.LIST.IMPORT_WARNINGS') }}</p>
        <ul class="mt-1 list-disc space-y-0.5 pl-5">
          <li v-for="(warning, index) in importWarnings" :key="index" class="break-words text-xs">
            {{ warning }}
          </li>
        </ul>
      </template>
    </div>
    <p
      v-if="importError"
      class="mb-3 break-words rounded-xl border border-red-300 bg-red-50 px-4 py-3 text-sm text-red-700 dark:border-red-800 dark:bg-red-950 dark:text-red-300"
    >
      {{ importError }}
    </p>

    <div
      v-if="loadError"
      class="mb-3 flex flex-wrap items-center gap-3 rounded-xl border border-red-300 bg-red-50 px-4 py-3 text-sm text-red-700 dark:border-red-800 dark:bg-red-950 dark:text-red-300"
    >
      <p class="min-w-0 flex-1 break-words">{{ loadError }}</p>
      <Button
        variant="secondary"
        :label="t('CONVERSATION_FLOW.LIST.RETRY')"
        icon="i-lucide-refresh-cw"
        @click="loadFlows"
      />
    </div>

    <section class="mb-4">
      <p class="text-sm font-semibold text-n-slate-12">
        {{ t('CONVERSATION_FLOW.LIST.TEMPLATES_TITLE') }}
      </p>
      <p class="mb-2 text-xs text-n-slate-11">
        {{ t('CONVERSATION_FLOW.LIST.TEMPLATES_DESCRIPTION') }}
      </p>
      <div class="grid grid-cols-1 gap-2 min-[430px]:grid-cols-2 xl:grid-cols-3">
        <div
          v-for="template in flowTemplates()"
          :key="template.key"
          class="flex min-w-0 flex-col gap-1 rounded-xl border border-n-strong bg-n-background p-3"
        >
          <p class="flex items-center gap-1.5 text-sm font-semibold text-n-slate-12">
            <Icon :icon="template.icon" class="size-4 shrink-0 text-n-slate-11" />
            <span class="min-w-0 truncate">{{ template.name }}</span>
          </p>
          <p class="flex-1 text-xs text-n-slate-11">{{ template.description }}</p>
          <button
            type="button"
            :disabled="!!creatingTemplate"
            class="mt-1 self-start rounded-lg border border-n-strong px-3 py-1.5 text-xs font-semibold text-n-slate-12 transition hover:bg-n-alpha-2 disabled:opacity-50"
            @click="useTemplate(template)"
          >
            {{ creatingTemplate === template.key
              ? t('CONVERSATION_FLOW.LIST.TEMPLATE_CREATING')
              : t('CONVERSATION_FLOW.LIST.USE_TEMPLATE') }}
          </button>
        </div>
      </div>
    </section>

    <div
      v-if="loading && !flows.length"
      class="py-8 text-center text-sm text-n-slate-11"
    >
      {{ t('CONVERSATION_FLOW.LIST.LOADING') }}
    </div>
    <div
      v-else-if="!flows.length && !loadError"
      class="rounded-xl border border-n-strong bg-n-background p-8 text-center text-sm text-n-slate-11"
    >
      {{ t('CONVERSATION_FLOW.LIST.EMPTY') }}
    </div>
    <div v-else class="flex flex-col gap-3">
      <div
        v-for="flow in flows"
        :key="flow.id"
        class="flex flex-wrap items-center gap-3 rounded-xl border border-n-strong bg-n-background p-4"
      >
        <button
          type="button"
          class="min-w-0 flex-1 text-left"
          @click="openFlow(flow)"
        >
          <span class="block truncate text-sm font-semibold text-n-slate-12">
            {{ flow.name }}
          </span>
          <span class="mt-0.5 block text-xs text-n-slate-11">
            {{ triggerLabel(flow) }} · {{ flow.steps?.length || 0 }}
            {{ t('CONVERSATION_FLOW.LIST.STEPS') }}
          </span>
        </button>
        <label class="flex cursor-pointer items-center gap-2 text-xs text-n-slate-11">
          <input
            type="checkbox"
            :checked="flow.active"
            class="h-4 w-4 accent-n-brand"
            @change="toggleActive(flow)"
          />
          {{ t('CONVERSATION_FLOW.LIST.ACTIVE') }}
        </label>
        <Button
          variant="secondary"
          :label="t('CONVERSATION_FLOW.LIST.EDIT')"
          @click="openFlow(flow)"
        />
        <Button
          variant="secondary"
          :label="t('CONVERSATION_FLOW.LIST.RUNS')"
          @click="toggleRuns(flow)"
        />
        <Button
          variant="secondary"
          :label="t('CONVERSATION_FLOW.LIST.EXPORT_JSON')"
          icon="i-lucide-download"
          @click="exportFlow(flow)"
        />
        <Button
          variant="destructive"
          :label="t('CONVERSATION_FLOW.LIST.DELETE')"
          @click="deleteFlow(flow)"
        />
        <div v-if="openRunsId === flow.id" class="w-full rounded-xl bg-n-alpha-2 p-3">
          <p v-if="!(runsByFlow[flow.id] || []).length" class="text-xs text-n-slate-11">
            {{ t('CONVERSATION_FLOW.LIST.RUNS_EMPTY') }}
          </p>
          <div v-for="run in runsByFlow[flow.id] || []" :key="run.id" class="mb-3 last:mb-0">
            <p class="text-xs font-semibold text-n-slate-12">
              #{{ run.id }} · {{ runStatusLabel(run.status) }} · {{ new Date(run.created_at).toLocaleString() }}
            </p>
            <ul class="mt-1 space-y-0.5">
              <li v-for="(line, index) in run.log || []" :key="index" class="break-words text-xs text-n-slate-11">
                {{ line.entry }}
              </li>
            </ul>
          </div>
        </div>
      </div>
    </div>
  </SettingsLayout>
</template>
