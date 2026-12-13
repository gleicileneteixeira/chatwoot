<script setup>
import { ref, computed, onMounted } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useStore } from 'dashboard/composables/store';
import { DirectUpload } from 'activestorage';
import {
  getDirectUploadUrl,
  setDirectUploadAuthHeaders,
} from 'dashboard/helper/directUploadsHelper';
import ConversationFlowsAPI from 'dashboard/api/conversationFlows';
import PipelinesAPI from 'dashboard/api/pipelines';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

const route = useRoute();
const router = useRouter();
const store = useStore();
const { t } = useI18n();

// Cores por tipo de bloco, como no print da usuária: Início verde,
// Enviar Texto azul, Capturar Input rosa, Switch roxo, e assim por diante.
const BLOCK_DEFS = [
  { type: 'start', icon: 'i-lucide-play', chip: 'bg-emerald-100 text-emerald-700 dark:bg-emerald-900/40 dark:text-emerald-300', strip: 'bg-emerald-500' },
  { type: 'send_text', icon: 'i-lucide-message-square-text', chip: 'bg-blue-100 text-blue-700 dark:bg-blue-900/40 dark:text-blue-300', strip: 'bg-blue-500' },
  { type: 'send_file', icon: 'i-lucide-paperclip', chip: 'bg-sky-100 text-sky-700 dark:bg-sky-900/40 dark:text-sky-300', strip: 'bg-sky-500' },
  { type: 'condition', icon: 'i-lucide-git-branch', chip: 'bg-amber-100 text-amber-700 dark:bg-amber-900/40 dark:text-amber-300', strip: 'bg-amber-500' },
  { type: 'switch', icon: 'i-lucide-split', chip: 'bg-purple-100 text-purple-700 dark:bg-purple-900/40 dark:text-purple-300', strip: 'bg-purple-500' },
  { type: 'delay', icon: 'i-lucide-clock', chip: 'bg-slate-100 text-slate-700 dark:bg-slate-700/60 dark:text-slate-300', strip: 'bg-slate-500' },
  { type: 'change_status', icon: 'i-lucide-refresh-cw', chip: 'bg-teal-100 text-teal-700 dark:bg-teal-900/40 dark:text-teal-300', strip: 'bg-teal-500' },
  { type: 'add_labels', icon: 'i-lucide-tag', chip: 'bg-fuchsia-100 text-fuchsia-700 dark:bg-fuchsia-900/40 dark:text-fuchsia-300', strip: 'bg-fuchsia-500' },
  { type: 'remove_labels', icon: 'i-lucide-tag-x', chip: 'bg-pink-100 text-pink-700 dark:bg-pink-900/40 dark:text-pink-300', strip: 'bg-pink-500' },
  { type: 'assign_agent', icon: 'i-lucide-user-plus', chip: 'bg-indigo-100 text-indigo-700 dark:bg-indigo-900/40 dark:text-indigo-300', strip: 'bg-indigo-500' },
  { type: 'unassign_agent', icon: 'i-lucide-user-x', chip: 'bg-indigo-100 text-indigo-400 dark:bg-indigo-900/40 dark:text-indigo-300', strip: 'bg-indigo-300' },
  { type: 'assign_team', icon: 'i-lucide-users', chip: 'bg-cyan-100 text-cyan-700 dark:bg-cyan-900/40 dark:text-cyan-300', strip: 'bg-cyan-500' },
  { type: 'unassign_team', icon: 'i-lucide-users', chip: 'bg-cyan-100 text-cyan-400 dark:bg-cyan-900/40 dark:text-cyan-300', strip: 'bg-cyan-300' },
  { type: 'resolve_conversation', icon: 'i-lucide-check-circle-2', chip: 'bg-green-100 text-green-700 dark:bg-green-900/40 dark:text-green-300', strip: 'bg-green-600' },
  { type: 'reopen_conversation', icon: 'i-lucide-rotate-ccw', chip: 'bg-lime-100 text-lime-700 dark:bg-lime-900/40 dark:text-lime-300', strip: 'bg-lime-500' },
  { type: 'snooze_conversation', icon: 'i-lucide-alarm-clock', chip: 'bg-orange-100 text-orange-700 dark:bg-orange-900/40 dark:text-orange-300', strip: 'bg-orange-500' },
  { type: 'send_private_note', icon: 'i-lucide-sticky-note', chip: 'bg-stone-100 text-stone-700 dark:bg-stone-700/60 dark:text-stone-300', strip: 'bg-stone-500' },
  { type: 'send_webhook', icon: 'i-lucide-webhook', chip: 'bg-rose-100 text-rose-700 dark:bg-rose-900/40 dark:text-rose-300', strip: 'bg-rose-500' },
  { type: 'ai_agent', icon: 'i-lucide-bot', chip: 'bg-violet-100 text-violet-700 dark:bg-violet-900/40 dark:text-violet-300', strip: 'bg-violet-500' },
  { type: 'wait_reply', icon: 'i-lucide-hourglass', chip: 'bg-yellow-100 text-yellow-700 dark:bg-yellow-900/40 dark:text-yellow-300', strip: 'bg-yellow-500' },
  { type: 'capture_input', icon: 'i-lucide-keyboard', chip: 'bg-pink-100 text-pink-700 dark:bg-pink-900/40 dark:text-pink-300', strip: 'bg-pink-500' },
  { type: 'move_deal_stage', icon: 'i-lucide-kanban-square', chip: 'bg-orange-100 text-orange-700 dark:bg-orange-900/40 dark:text-orange-300', strip: 'bg-orange-500' },
  { type: 'create_deal', icon: 'i-lucide-handshake', chip: 'bg-emerald-100 text-emerald-700 dark:bg-emerald-900/40 dark:text-emerald-300', strip: 'bg-emerald-600' },
  { type: 'add_contact_labels', icon: 'i-lucide-user-tag', chip: 'bg-fuchsia-100 text-fuchsia-700 dark:bg-fuchsia-900/40 dark:text-fuchsia-300', strip: 'bg-fuchsia-600' },
  { type: 'remove_contact_labels', icon: 'i-lucide-user-x', chip: 'bg-pink-100 text-pink-700 dark:bg-pink-900/40 dark:text-pink-300', strip: 'bg-pink-600' },
  { type: 'notify_agent', icon: 'i-lucide-bell-ring', chip: 'bg-red-100 text-red-700 dark:bg-red-900/40 dark:text-red-300', strip: 'bg-red-500' },
  { type: 'send_audio', icon: 'i-lucide-audio-lines', chip: 'bg-sky-100 text-sky-700 dark:bg-sky-900/40 dark:text-sky-300', strip: 'bg-sky-600' },
  { type: 'set_variable', icon: 'i-lucide-variable', chip: 'bg-violet-100 text-violet-700 dark:bg-violet-900/40 dark:text-violet-300', strip: 'bg-violet-600' },
];

const TRIGGER_TYPES = [
  'conversation_created', 'message_received', 'message_sent',
  'conversation_status_changed', 'label_added',
  'deal_created', 'deal_moved_to_stage', 'deal_won', 'deal_lost',
  'webhook',
];

const blockDef = type => BLOCK_DEFS.find(def => def.type === type) || BLOCK_DEFS[0];
const blockLabel = type => t(`CONVERSATION_FLOW.BLOCKS.${type.toUpperCase()}`);

const flow = ref({
  id: null,
  name: '',
  trigger_type: 'conversation_created',
  trigger_config: { keywords: [], keyword_operator: 'contains', only_unassigned: false, stage_id: '', pipeline_id: '', label: '', status: '' },
  inbox_id: null,
  active: true,
  webhook_token: '',
});
const steps = ref([]);
const selectedUid = ref(null);
const saving = ref(false);
const uploading = ref(false);
let tmpCounter = 0;

const inboxes = computed(() => store.getters['inboxes/getInboxes'] || []);
const agents = computed(() => store.getters['agents/getAgents'] || []);
const teams = computed(() => store.getters['teams/getTeams'] || []);
const labels = computed(() => store.getters['labels/getLabels'] || []);
const pipelines = ref([]);
const allStages = computed(() =>
  pipelines.value.flatMap(pipeline =>
    (pipeline.stages || []).map(stage => ({ ...stage, pipelineName: pipeline.name }))
  )
);
const keywordsText = computed({
  get: () => (flow.value.trigger_config.keywords || []).join(', '),
  set: value => {
    flow.value.trigger_config.keywords = value.split(',').map(k => k.trim()).filter(Boolean);
  },
});

const selectedStep = computed(() =>
  steps.value.find(step => step.uid === selectedUid.value)
);

const triggerUrl = computed(() =>
  flow.value.id
    ? `${window.location.origin}/api/v1/conversation_flows/${flow.value.id}/trigger`
    : ''
);

const defaultConfig = type => {
  switch (type) {
    case 'send_text':
      return { text: '' };
    case 'send_file':
      return { media_type: 'image', blob_signed_id: '', file_name: '', caption: '' };
    case 'condition':
      return { operator: 'contains', value: '' };
    case 'switch':
      return { cases: [{ operator: 'contains', value: '', targetUid: '' }] };
    case 'delay':
      return { seconds: 5 };
    case 'change_status':
      return { status: 'resolved' };
    case 'add_labels':
    case 'remove_labels':
      return { labels: [] };
    case 'assign_agent':
      return { agent_id: '' };
    case 'assign_team':
      return { team_id: '' };
    case 'snooze_conversation':
      return { hours: 24 };
    case 'send_private_note':
      return { text: '' };
    case 'send_webhook':
      return { url: '' };
    case 'ai_agent':
      return { prompt: '' };
    case 'wait_reply':
      return { timeout_minutes: 30, timeout_action: 'resolve', timeout_message: '', timeout_next_step_id: '' };
    case 'capture_input':
      return { field: 'resposta', timeout_minutes: 30, timeout_action: 'resolve', timeout_message: '', timeout_next_step_id: '' };
    case 'move_deal_stage':
      return { stage_id: '', next_stage: false };
    case 'create_deal':
      return { pipeline_id: '', stage_id: '', name: '{{contato.nome}}', amount: 0, avoid_duplicate: true };
    case 'add_contact_labels':
    case 'remove_contact_labels':
      return { labels: [] };
    case 'notify_agent':
      return { agent_id: '', message: '' };
    case 'send_audio':
      return { media_type: 'audio', blob_signed_id: '', file_name: '', caption: '' };
    case 'set_variable':
      return { field: '', value: '' };
    default:
      return {};
  }
};

const newStep = type => {
  tmpCounter += 1;
  return {
    uid: `tmp-${tmpCounter}`,
    id: null,
    block_type: type,
    config: defaultConfig(type),
    nextUid: '',
    trueUid: '',
    falseUid: '',
  };
};

const addBlock = type => {
  const step = newStep(type);
  steps.value.push(step);
  selectedUid.value = step.uid;
};

const moveStep = (index, direction) => {
  const target = index + direction;
  if (target < 0 || target >= steps.value.length) return;
  const [step] = steps.value.splice(index, 1);
  steps.value.splice(target, 0, step);
};

const removeStep = index => {
  const removed = steps.value[index];
  steps.value.splice(index, 1);
  if (selectedUid.value === removed.uid) selectedUid.value = null;
};

const stepTitle = step => {
  const index = steps.value.findIndex(item => item.uid === step.uid) + 1;
  return `${index}. ${blockLabel(step.block_type)}`;
};

const stepSummary = step => {
  const config = step.config || {};
  switch (step.block_type) {
    case 'send_text':
    case 'send_private_note':
      return config.text || '';
    case 'send_file':
      return config.file_name || t(`CONVERSATION_FLOW.BUILDER.MEDIA_${(config.media_type || 'image').toUpperCase()}`);
    case 'condition':
      return config.value ? `${config.operator} "${config.value}"` : '';
    case 'switch':
      return `${(config.cases || []).length} ${t('CONVERSATION_FLOW.BUILDER.CASES')}`;
    case 'delay':
      return `${config.seconds || 0}s`;
    case 'snooze_conversation':
      return `${config.hours || 24}h`;
    case 'wait_reply':
    case 'capture_input':
      return config.timeout_minutes
        ? t('CONVERSATION_FLOW.BUILDER.WAIT_TIMEOUT', { minutes: config.timeout_minutes })
        : t('CONVERSATION_FLOW.BUILDER.WAIT_FOREVER');
    case 'send_webhook':
      return config.url || '';
    case 'ai_agent':
      return config.prompt || '';
    case 'change_status':
      return config.status || '';
    default:
      return '';
  }
};

const labelsText = step => (step.config.labels || []).join(', ');
const onLabelsInput = (step, event) => {
  step.config.labels = event.target.value.split(',').map(label => label.trim()).filter(Boolean);
};

const insertVariable = variable => {
  if (!selectedStep.value) return;
  selectedStep.value.config.text = `${selectedStep.value.config.text || ''}${variable}`;
};

const copyText = async text => {
  try {
    await navigator.clipboard.writeText(text);
    useAlert(t('CONVERSATION_FLOW.BUILDER.COPIED'));
  } catch {
    useAlert(t('CONVERSATION_FLOW.BUILDER.COPY_ERROR'));
  }
};

const onFileSelected = async (step, event) => {
  const file = event.target.files?.[0];
  if (!file) return;
  uploading.value = true;
  try {
    const upload = new DirectUpload(file, getDirectUploadUrl(), setDirectUploadAuthHeaders());
    const blob = await new Promise((resolve, reject) => {
      upload.create((error, result) => (error ? reject(error) : resolve(result)));
    });
    step.config.blob_signed_id = blob.signed_id;
    step.config.file_name = blob.filename;
  } catch {
    useAlert(t('CONVERSATION_FLOW.BUILDER.UPLOAD_ERROR'));
  } finally {
    uploading.value = false;
  }
};

const mediaAccept = step => {
  switch (step.config.media_type) {
    case 'image':
      return 'image/*';
    case 'video':
      return 'video/*';
    case 'audio':
      return 'audio/*';
    default:
      return '*/*';
  }
};

const loadFlow = async () => {
  const id = route.params.id;
  if (!id) {
    steps.value = [newStep('start')];
    selectedUid.value = steps.value[0].uid;
    return;
  }
  try {
    const { data } = await ConversationFlowsAPI.show(id);
    const payload = data.payload || data;
    flow.value = {
      id: payload.id,
      name: payload.name,
      trigger_type: payload.trigger_type,
      trigger_config: { keywords: [], keyword_operator: 'contains', only_unassigned: false, stage_id: '', pipeline_id: '', label: '', status: '', ...(payload.trigger_config || {}) },
      inbox_id: payload.inbox_id,
      active: payload.active,
      webhook_token: payload.webhook_token,
    };
    steps.value = (payload.steps || []).map(step => {
      const config = step.config || defaultConfig(step.block_type);
      if (step.block_type === 'switch' && !Array.isArray(config.cases)) {
        config.cases = [{ operator: 'contains', value: '', targetUid: '' }];
      }
      if (config.timeout_next_step_id) {
        config.timeout_next_step_id = `s${config.timeout_next_step_id}`;
      }
      if (Array.isArray(config.cases)) {
        config.cases = config.cases.map(flowCase => ({
          ...flowCase,
          targetUid: flowCase.next_step_id ? `s${flowCase.next_step_id}` : '',
        }));
      }
      return {
        uid: `s${step.id}`,
        id: step.id,
        block_type: step.block_type,
        config,
        nextUid: step.next_step_id ? `s${step.next_step_id}` : '',
        trueUid: step.true_step_id ? `s${step.true_step_id}` : '',
        falseUid: step.false_step_id ? `s${step.false_step_id}` : '',
      };
    });
    if (steps.value.length) selectedUid.value = steps.value[0].uid;
  } catch {
    useAlert(t('CONVERSATION_FLOW.BUILDER.LOAD_ERROR'));
  }
};

// Os links entre blocos (condição/switch) apontam para o uid do bloco
// de destino. Na primeira gravação os blocos novos ainda não têm id:
// gravamos sem os links e depois gravamos de novo com os ids reais.
const buildStepsPayload = (uidToId, withLinks) =>
  steps.value.map((step, index) => {
    const payload = {
      id: uidToId[step.uid] || undefined,
      block_type: step.block_type,
      position: index + 1,
      config: step.config,
    };
    if (withLinks) {
      payload.next_step_id = uidToId[step.nextUid] || null;
      payload.true_step_id = uidToId[step.trueUid] || null;
      payload.false_step_id = uidToId[step.falseUid] || null;
    }
    return payload;
  });

const hasLinks = () =>
  steps.value.some(
    step => step.nextUid || step.trueUid || step.falseUid || (step.config.cases || []).some(c => c.targetUid)
  );

const saveFlow = async () => {
  if (!flow.value.name.trim()) {
    useAlert(t('CONVERSATION_FLOW.BUILDER.NAME_REQUIRED'));
    return;
  }
  saving.value = true;
  try {
    const basePayload = {
      name: flow.value.name,
      trigger_type: flow.value.trigger_type,
      trigger_config: flow.value.trigger_config,
      inbox_id: flow.value.inbox_id || null,
      active: flow.value.active,
      steps_attributes: buildStepsPayload({}, false),
    };
    const { data } = flow.value.id
      ? await ConversationFlowsAPI.update(flow.value.id, basePayload)
      : await ConversationFlowsAPI.create(basePayload);
    const saved = data.payload || data;
    const uidToId = {};
    (saved.steps || []).forEach((savedStep, index) => {
      uidToId[steps.value[index].uid] = savedStep.id;
      steps.value[index].id = savedStep.id;
    });
    flow.value.id = saved.id;
    flow.value.webhook_token = saved.webhook_token;
    if (hasLinks()) {
      const linkPayload = {
        steps_attributes: buildStepsPayload(uidToId, true),
      };
      // Os casos do Switch guardam o destino no config.
      linkPayload.steps_attributes.forEach((stepPayload, index) => {
        const step = steps.value[index];
        const cases = step.config.cases;
        if (cases) {
          stepPayload.config = {
            ...step.config,
            cases: cases.map(flowCase => ({
              ...flowCase,
              next_step_id: uidToId[flowCase.targetUid] || null,
              targetUid: undefined,
            })),
          };
        }
        // O destino do tempo esgotado também guarda o uid na tela.
        if (step.config.timeout_next_step_id) {
          stepPayload.config = {
            ...stepPayload.config,
            timeout_next_step_id: uidToId[step.config.timeout_next_step_id] || null,
          };
        }
      });
      await ConversationFlowsAPI.update(flow.value.id, linkPayload);
    }
    useAlert(t('CONVERSATION_FLOW.BUILDER.SAVE_SUCCESS'));
    router.push({ name: 'flows_list' });
  } catch {
    useAlert(t('CONVERSATION_FLOW.BUILDER.SAVE_ERROR'));
  } finally {
    saving.value = false;
  }
};

const goBack = () => router.push({ name: 'flows_list' });

onMounted(async () => {
  // A barra lateral já carrega caixas/agentes/equipes/etiquetas ao abrir
  // o app; só buscar de novo se a store estiver vazia.
  if (!inboxes.value.length) store.dispatch('inboxes/get').catch(() => {});
  if (!agents.value.length) store.dispatch('agents/get').catch(() => {});
  if (!teams.value.length) store.dispatch('teams/get').catch(() => {});
  if (!labels.value.length) store.dispatch('labels/get').catch(() => {});
  PipelinesAPI.get().then(({ data }) => { pipelines.value = data.payload || []; }).catch(() => {});
  loadFlow();
});
</script>

<template>
  <SettingsLayout>
    <BaseSettingsHeader
      :title="t('CONVERSATION_FLOW.BUILDER.TITLE')"
      :description="t('CONVERSATION_FLOW.BUILDER.DESCRIPTION')"
    >
      <template #actions>
        <Button variant="secondary" :label="t('CONVERSATION_FLOW.BUILDER.BACK')" @click="goBack" />
        <Button
          :label="saving ? t('CONVERSATION_FLOW.BUILDER.SAVING') : t('CONVERSATION_FLOW.BUILDER.SAVE')"
          :disabled="saving"
          @click="saveFlow"
        />
      </template>
    </BaseSettingsHeader>

    <div class="mb-4 flex flex-wrap items-end gap-3 rounded-xl border border-n-strong bg-n-background p-4">
      <label class="min-w-48 flex-1">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.FLOW_NAME') }}
        </span>
        <input
          v-model="flow.name"
          type="text"
          class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12"
          :placeholder="t('CONVERSATION_FLOW.BUILDER.FLOW_NAME_PLACEHOLDER')"
        />
      </label>
      <label class="min-w-48 flex-1">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.INBOX') }}
        </span>
        <select
          v-model="flow.inbox_id"
          class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12"
        >
          <option :value="null">{{ t('CONVERSATION_FLOW.BUILDER.ALL_INBOXES') }}</option>
          <option v-for="inbox in inboxes" :key="inbox.id" :value="inbox.id">
            {{ inbox.name }}
          </option>
        </select>
      </label>
      <label class="min-w-48 flex-1">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.TRIGGER') }}
        </span>
        <select
          v-model="flow.trigger_type"
          class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12"
        >
          <option v-for="trigger in TRIGGER_TYPES" :key="trigger" :value="trigger">
            {{ t(`CONVERSATION_FLOW.TRIGGERS.${trigger.toUpperCase()}`) }}
          </option>
        </select>
      </label>
      <label class="flex cursor-pointer items-center gap-2 pb-2 text-xs text-n-slate-11">
        <input v-model="flow.active" type="checkbox" class="h-4 w-4 accent-n-brand" />
        {{ t('CONVERSATION_FLOW.BUILDER.ACTIVE') }}
      </label>
    </div>

    <div class="mb-4 flex flex-wrap items-end gap-3 rounded-xl border border-n-strong bg-n-background p-4">
      <label v-if="['message_received', 'message_sent'].includes(flow.trigger_type)" class="min-w-56 flex-1">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.KEYWORDS') }}</span>
        <input v-model="keywordsText" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.KEYWORDS_PLACEHOLDER')" />
      </label>
      <label v-if="['message_received', 'message_sent'].includes(flow.trigger_type)" class="min-w-40">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.KEYWORD_OPERATOR') }}</span>
        <select v-model="flow.trigger_config.keyword_operator" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
          <option value="contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_CONTAINS') }}</option>
          <option value="equals">{{ t('CONVERSATION_FLOW.BUILDER.OP_EQUALS') }}</option>
          <option value="starts_with">{{ t('CONVERSATION_FLOW.BUILDER.OP_STARTS_WITH') }}</option>
        </select>
      </label>
      <label v-if="flow.trigger_type === 'deal_moved_to_stage'" class="min-w-56 flex-1">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.STAGE') }}</span>
        <select v-model="flow.trigger_config.stage_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
          <option value="">{{ t('CONVERSATION_FLOW.BUILDER.ANY_STAGE') }}</option>
          <option v-for="stage in allStages" :key="stage.id" :value="stage.id">{{ stage.pipelineName }} · {{ stage.name }}</option>
        </select>
      </label>
      <label v-if="flow.trigger_type === 'label_added'" class="min-w-56 flex-1">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LABEL') }}</span>
        <input v-model="flow.trigger_config.label" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
      </label>
      <label v-if="flow.trigger_type === 'conversation_status_changed'" class="min-w-48 flex-1">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.NEW_STATUS') }}</span>
        <select v-model="flow.trigger_config.status" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
          <option value="">{{ t('CONVERSATION_FLOW.BUILDER.ANY_STATUS') }}</option>
          <option value="open">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_OPEN') }}</option>
          <option value="pending">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_PENDING') }}</option>
          <option value="resolved">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_RESOLVED') }}</option>
          <option value="snoozed">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_SNOOZED') }}</option>
        </select>
      </label>
      <label class="flex cursor-pointer items-center gap-2 pb-2 text-xs text-n-slate-11">
        <input v-model="flow.trigger_config.only_unassigned" type="checkbox" class="h-4 w-4 accent-n-brand" />
        {{ t('CONVERSATION_FLOW.BUILDER.ONLY_UNASSIGNED') }}
      </label>
    </div>

    <div
      v-if="flow.trigger_type === 'webhook' && flow.id"
      class="mb-4 rounded-xl border border-n-brand/30 bg-n-brand/5 p-4"
    >
      <p class="text-sm font-semibold text-n-slate-12">
        {{ t('CONVERSATION_FLOW.BUILDER.WEBHOOK_TRIGGER_TITLE') }}
      </p>
      <p class="mt-1 text-xs text-n-slate-11">
        {{ t('CONVERSATION_FLOW.BUILDER.WEBHOOK_TRIGGER_HELP') }}
      </p>
      <div class="mt-3 flex flex-wrap items-center gap-2">
        <code class="min-w-0 flex-1 break-all rounded-lg bg-n-background px-3 py-2 text-xs text-n-slate-12">
          POST {{ triggerUrl }}
        </code>
        <Button variant="secondary" :label="t('CONVERSATION_FLOW.BUILDER.COPY')" @click="copyText(triggerUrl)" />
      </div>
      <div class="mt-2 flex flex-wrap items-center gap-2">
        <code class="min-w-0 flex-1 break-all rounded-lg bg-n-background px-3 py-2 text-xs text-n-slate-12">
          X-Flow-Token: {{ flow.webhook_token }}
        </code>
        <Button variant="secondary" :label="t('CONVERSATION_FLOW.BUILDER.COPY')" @click="copyText(flow.webhook_token)" />
      </div>
    </div>

    <div class="flex flex-col gap-4 lg:flex-row">
      <!-- Paleta de blocos -->
      <div class="w-full shrink-0 lg:w-56">
        <p class="mb-2 text-xs font-semibold uppercase tracking-wide text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.PALETTE') }}
        </p>
        <div class="grid grid-cols-2 gap-2 lg:grid-cols-1">
          <button
            v-for="def in BLOCK_DEFS"
            :key="def.type"
            type="button"
            :disabled="def.type === 'start' && steps.some(step => step.block_type === 'start')"
            class="flex items-center gap-2 rounded-xl border border-n-strong bg-n-background px-3 py-2 text-left text-xs font-medium text-n-slate-12 transition hover:shadow-sm disabled:opacity-40"
            @click="addBlock(def.type)"
          >
            <span :class="['flex h-7 w-7 shrink-0 items-center justify-center rounded-lg', def.chip]">
              <Icon :icon="def.icon" class="size-4" />
            </span>
            {{ blockLabel(def.type) }}
          </button>
        </div>
      </div>

      <!-- Canvas: blocos ligados em ordem -->
      <div class="min-w-0 flex-1">
        <p class="mb-2 text-xs font-semibold uppercase tracking-wide text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.CANVAS') }}
        </p>
        <div class="flex flex-col items-stretch">
          <template v-for="(step, index) in steps" :key="step.uid">
            <div
              v-if="index > 0"
              class="mx-auto flex h-6 w-px flex-col items-center bg-n-strong"
              aria-hidden="true"
            >
              <span class="mt-4 text-[10px] leading-none text-n-slate-11">▼</span>
            </div>
            <div
              role="button"
              tabindex="0"
              class="cursor-pointer overflow-hidden rounded-2xl border bg-white shadow-sm transition dark:bg-slate-800"
              :class="selectedUid === step.uid ? 'border-n-brand ring-2 ring-n-brand/40' : 'border-slate-200 dark:border-slate-700'"
              @click="selectedUid = step.uid"
              @keydown.enter="selectedUid = step.uid"
            >
              <div :class="['h-1.5 w-full', blockDef(step.block_type).strip]" />
              <div class="flex items-start gap-3 p-3">
                <span :class="['flex h-9 w-9 shrink-0 items-center justify-center rounded-xl', blockDef(step.block_type).chip]">
                  <Icon :icon="blockDef(step.block_type).icon" class="size-5" />
                </span>
                <div class="min-w-0 flex-1">
                  <p class="truncate text-sm font-semibold text-slate-900 dark:text-white">
                    {{ stepTitle(step) }}
                  </p>
                  <p v-if="stepSummary(step)" class="mt-0.5 line-clamp-2 break-words text-xs text-slate-500 dark:text-slate-400">
                    {{ stepSummary(step) }}
                  </p>
                </div>
                <div class="flex shrink-0 flex-col gap-1">
                  <button type="button" class="rounded p-1 text-slate-400 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-700" :title="t('CONVERSATION_FLOW.BUILDER.MOVE_UP')" @click.stop="moveStep(index, -1)">▲</button>
                  <button type="button" class="rounded p-1 text-slate-400 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-700" :title="t('CONVERSATION_FLOW.BUILDER.MOVE_DOWN')" @click.stop="moveStep(index, 1)">▼</button>
                  <button type="button" class="rounded p-1 text-slate-400 hover:bg-red-100 hover:text-red-600" :title="t('CONVERSATION_FLOW.BUILDER.DELETE')" @click.stop="removeStep(index)">✕</button>
                </div>
              </div>
            </div>
          </template>
          <p v-if="!steps.length" class="rounded-2xl border border-dashed border-n-strong p-6 text-center text-sm text-n-slate-11">
            {{ t('CONVERSATION_FLOW.BUILDER.EMPTY_CANVAS') }}
          </p>
        </div>
      </div>

      <!-- Painel do bloco selecionado -->
      <div class="w-full shrink-0 lg:w-80">
        <p class="mb-2 text-xs font-semibold uppercase tracking-wide text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.EDITOR') }}
        </p>
        <div v-if="!selectedStep" class="rounded-2xl border border-n-strong bg-n-background p-4 text-sm text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.SELECT_BLOCK') }}
        </div>
        <div v-else class="rounded-2xl border border-n-strong bg-n-background p-4">
          <div class="mb-3 flex items-center gap-2">
            <span :class="['flex h-8 w-8 items-center justify-center rounded-lg', blockDef(selectedStep.block_type).chip]">
              <Icon :icon="blockDef(selectedStep.block_type).icon" class="size-4" />
            </span>
            <p class="text-sm font-semibold text-n-slate-12">{{ stepTitle(selectedStep) }}</p>
          </div>

          <template v-if="selectedStep.block_type === 'send_text' || selectedStep.block_type === 'send_private_note'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">
              {{ t('CONVERSATION_FLOW.BUILDER.MESSAGE') }}
            </label>
            <textarea
              v-model="selectedStep.config.text"
              rows="4"
              class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12"
            />
            <div class="mt-2 flex flex-wrap gap-1">
              <button type="button" class="rounded-full border border-n-strong px-2 py-0.5 text-xs text-n-slate-11" @click="insertVariable('{{contato.nome}}')">{{ t('CONVERSATION_FLOW.BUILDER.VAR_CONTACT') }}</button>
              <button type="button" class="rounded-full border border-n-strong px-2 py-0.5 text-xs text-n-slate-11" @click="insertVariable('{{agente.nome}}')">{{ t('CONVERSATION_FLOW.BUILDER.VAR_AGENT') }}</button>
            </div>
          </template>

          <template v-if="selectedStep.block_type === 'send_file'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">
              {{ t('CONVERSATION_FLOW.BUILDER.MEDIA_TYPE') }}
            </label>
            <select v-model="selectedStep.config.media_type" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="image">{{ t('CONVERSATION_FLOW.BUILDER.MEDIA_IMAGE') }}</option>
              <option value="video">{{ t('CONVERSATION_FLOW.BUILDER.MEDIA_VIDEO') }}</option>
              <option value="audio">{{ t('CONVERSATION_FLOW.BUILDER.MEDIA_AUDIO') }}</option>
              <option value="document">{{ t('CONVERSATION_FLOW.BUILDER.MEDIA_DOCUMENT') }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">
              {{ t('CONVERSATION_FLOW.BUILDER.FILE') }}
            </label>
            <input type="file" :accept="mediaAccept(selectedStep)" class="w-full text-sm" @change="onFileSelected(selectedStep, $event)" />
            <p v-if="selectedStep.config.file_name" class="mt-2 text-xs text-n-slate-11">
              {{ selectedStep.config.file_name }}
            </p>
            <p v-if="uploading" class="mt-2 text-xs text-n-slate-11">
              {{ t('CONVERSATION_FLOW.BUILDER.UPLOADING') }}
            </p>
            <label class="mb-1 mt-3 block text-xs font-medium text-n-slate-11">
              {{ t('CONVERSATION_FLOW.BUILDER.CAPTION') }}
            </label>
            <input v-model="selectedStep.config.caption" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
          </template>

          <template v-if="selectedStep.block_type === 'condition'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CONDITION_OP') }}</label>
            <select v-model="selectedStep.config.operator" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_CONTAINS') }}</option>
              <option value="equals">{{ t('CONVERSATION_FLOW.BUILDER.OP_EQUALS') }}</option>
              <option value="not_contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_NOT_CONTAINS') }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CONDITION_VALUE') }}</label>
            <input v-model="selectedStep.config.value" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.IF_TRUE') }}</label>
            <select v-model="selectedStep.trueUid" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.NEXT_IN_ORDER') }}</option>
              <option v-for="step in steps" :key="step.uid" :value="step.uid">{{ stepTitle(step) }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.IF_FALSE') }}</label>
            <select v-model="selectedStep.falseUid" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.NEXT_IN_ORDER') }}</option>
              <option v-for="step in steps" :key="step.uid" :value="step.uid">{{ stepTitle(step) }}</option>
            </select>
          </template>

          <template v-if="selectedStep.block_type === 'switch'">
            <p class="mb-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.SWITCH_HELP') }}</p>
            <div v-for="(flowCase, caseIndex) in selectedStep.config.cases" :key="caseIndex" class="mb-3 rounded-lg border border-n-strong p-3">
              <select v-model="flowCase.operator" class="mb-2 w-full rounded-lg border border-n-strong bg-n-background px-2 py-1.5 text-sm text-n-slate-12">
                <option value="contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_CONTAINS') }}</option>
                <option value="equals">{{ t('CONVERSATION_FLOW.BUILDER.OP_EQUALS') }}</option>
              </select>
              <input v-model="flowCase.value" type="text" class="mb-2 w-full rounded-lg border border-n-strong bg-n-background px-2 py-1.5 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.CASE_VALUE')" />
              <select v-model="flowCase.targetUid" class="mb-2 w-full rounded-lg border border-n-strong bg-n-background px-2 py-1.5 text-sm text-n-slate-12">
                <option value="">{{ t('CONVERSATION_FLOW.BUILDER.NEXT_IN_ORDER') }}</option>
                <option v-for="step in steps" :key="step.uid" :value="step.uid">{{ stepTitle(step) }}</option>
              </select>
              <button type="button" class="text-xs text-red-500" @click="selectedStep.config.cases.splice(caseIndex, 1)">{{ t('CONVERSATION_FLOW.BUILDER.REMOVE_CASE') }}</button>
            </div>
            <button type="button" class="text-xs font-medium text-n-brand" @click="selectedStep.config.cases.push({ operator: 'contains', value: '', targetUid: '' })">
              + {{ t('CONVERSATION_FLOW.BUILDER.ADD_CASE') }}
            </button>
          </template>

          <template v-if="selectedStep.block_type === 'delay'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.DELAY_SECONDS') }}</label>
            <input v-model.number="selectedStep.config.seconds" type="number" min="0" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
          </template>

          <template v-if="selectedStep.block_type === 'change_status'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.NEW_STATUS') }}</label>
            <select v-model="selectedStep.config.status" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="open">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_OPEN') }}</option>
              <option value="pending">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_PENDING') }}</option>
              <option value="resolved">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_RESOLVED') }}</option>
              <option value="snoozed">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_SNOOZED') }}</option>
            </select>
          </template>

          <template v-if="selectedStep.block_type === 'add_labels' || selectedStep.block_type === 'remove_labels'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LABELS') }}</label>
            <input :value="labelsText(selectedStep)" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.LABELS_PLACEHOLDER')" @input="onLabelsInput(selectedStep, $event)" />
            <p class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LABELS_HELP') }}</p>
            <div class="mt-2 flex flex-wrap gap-1">
              <button v-for="label in labels" :key="label.id" type="button" class="rounded-full border border-n-strong px-2 py-0.5 text-xs text-n-slate-11" @click="selectedStep.config.labels = [...new Set([...(selectedStep.config.labels || []), label.title])]">
                {{ label.title }}
              </button>
            </div>
          </template>

          <template v-if="selectedStep.block_type === 'assign_agent'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AGENT') }}</label>
            <select v-model="selectedStep.config.agent_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
              <option v-for="agent in agents" :key="agent.id" :value="agent.id">{{ agent.name }}</option>
            </select>
          </template>

          <template v-if="selectedStep.block_type === 'assign_team'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TEAM') }}</label>
            <select v-model="selectedStep.config.team_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
              <option v-for="team in teams" :key="team.id" :value="team.id">{{ team.name }}</option>
            </select>
          </template>

          <template v-if="selectedStep.block_type === 'snooze_conversation'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.SNOOZE_HOURS') }}</label>
            <input v-model.number="selectedStep.config.hours" type="number" min="1" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
          </template>

          <template v-if="selectedStep.block_type === 'send_webhook'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.WEBHOOK_URL') }}</label>
            <input v-model="selectedStep.config.url" type="url" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" placeholder="https://..." />
            <p class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.WEBHOOK_HELP') }}</p>
          </template>

          <template v-if="selectedStep.block_type === 'ai_agent'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_PROMPT') }}</label>
            <textarea v-model="selectedStep.config.prompt" rows="4" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.AI_PROMPT_PLACEHOLDER')" />
            <p class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_HELP') }}</p>
          </template>

          <template v-if="selectedStep.block_type === 'wait_reply' || selectedStep.block_type === 'capture_input'">
            <template v-if="selectedStep.block_type === 'capture_input'">
              <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CAPTURE_FIELD') }}</label>
              <input v-model="selectedStep.config.field" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
            </template>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_MINUTES') }}</label>
            <input v-model.number="selectedStep.config.timeout_minutes" type="number" min="0" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
            <p class="mb-3 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_ZERO_HELP') }}</p>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_ACTION') }}</label>
            <select v-model="selectedStep.config.timeout_action" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="resolve">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_RESOLVE') }}</option>
              <option value="reminder">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_REMINDER') }}</option>
              <option value="go_to_step">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_GO_TO_STEP') }}</option>
            </select>
            <template v-if="selectedStep.config.timeout_action === 'reminder'">
              <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_MESSAGE') }}</label>
              <textarea v-model="selectedStep.config.timeout_message" rows="3" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
            </template>
            <template v-if="selectedStep.config.timeout_action === 'go_to_step'">
              <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_TARGET') }}</label>
              <select v-model="selectedStep.config.timeout_next_step_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
                <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
                <option v-for="step in steps" :key="step.uid" :value="step.uid">{{ stepTitle(step) }}</option>
              </select>
            </template>
          </template>

          <template v-if="selectedStep.block_type === 'move_deal_stage'">
            <label class="mb-2 flex cursor-pointer items-center gap-2 text-xs text-n-slate-11">
              <input v-model="selectedStep.config.next_stage" type="checkbox" class="h-4 w-4 accent-n-brand" />
              {{ t('CONVERSATION_FLOW.BUILDER.NEXT_STAGE') }}
            </label>
            <template v-if="!selectedStep.config.next_stage">
              <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.STAGE') }}</label>
              <select v-model="selectedStep.config.stage_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
                <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
                <option v-for="stage in allStages" :key="stage.id" :value="stage.id">{{ stage.pipelineName }} · {{ stage.name }}</option>
              </select>
            </template>
          </template>

          <template v-if="selectedStep.block_type === 'create_deal'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.PIPELINE') }}</label>
            <select v-model="selectedStep.config.pipeline_id" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.FIRST_PIPELINE') }}</option>
              <option v-for="pipeline in pipelines" :key="pipeline.id" :value="pipeline.id">{{ pipeline.name }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.DEAL_NAME') }}</label>
            <input v-model="selectedStep.config.name" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
            <label class="flex cursor-pointer items-center gap-2 text-xs text-n-slate-11">
              <input v-model="selectedStep.config.avoid_duplicate" type="checkbox" class="h-4 w-4 accent-n-brand" />
              {{ t('CONVERSATION_FLOW.BUILDER.AVOID_DUPLICATE') }}
            </label>
          </template>

          <template v-if="selectedStep.block_type === 'add_contact_labels' || selectedStep.block_type === 'remove_contact_labels'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LABELS') }}</label>
            <input :value="labelsText(selectedStep)" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.LABELS_PLACEHOLDER')" @input="onLabelsInput(selectedStep, $event)" />
            <div class="mt-2 flex flex-wrap gap-1">
              <button v-for="label in labels" :key="label.id" type="button" class="rounded-full border border-n-strong px-2 py-0.5 text-xs text-n-slate-11" @click="selectedStep.config.labels = [...new Set([...(selectedStep.config.labels || []), label.title])]">{{ label.title }}</button>
            </div>
          </template>

          <template v-if="selectedStep.block_type === 'notify_agent'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AGENT') }}</label>
            <select v-model="selectedStep.config.agent_id" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.ASSIGNEE') }}</option>
              <option v-for="agent in agents" :key="agent.id" :value="agent.id">{{ agent.name }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.MESSAGE') }}</label>
            <textarea v-model="selectedStep.config.message" rows="3" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
          </template>

          <template v-if="selectedStep.block_type === 'send_audio'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.FILE') }}</label>
            <input type="file" accept="audio/*" class="w-full text-sm" @change="onFileSelected(selectedStep, $event)" />
            <p v-if="selectedStep.config.file_name" class="mt-2 text-xs text-n-slate-11">{{ selectedStep.config.file_name }}</p>
            <p v-if="uploading" class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.UPLOADING') }}</p>
          </template>

          <template v-if="selectedStep.block_type === 'set_variable'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CAPTURE_FIELD') }}</label>
            <input v-model="selectedStep.config.field" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.VARIABLE_VALUE') }}</label>
            <input v-model="selectedStep.config.value" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
          </template>

          <p v-if="['start', 'unassign_agent', 'unassign_team', 'resolve_conversation', 'reopen_conversation'].includes(selectedStep.block_type)" class="text-xs text-n-slate-11">
            {{ t('CONVERSATION_FLOW.BUILDER.NO_CONFIG') }}
          </p>
        </div>
      </div>
    </div>
  </SettingsLayout>
</template>
