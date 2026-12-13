<script setup>
import { ref, computed, onMounted, watch } from 'vue';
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
import LeadColumnsAPI from 'dashboard/api/leadColumns';
import SlaAPI from 'dashboard/api/sla';
import MacrosAPI from 'dashboard/api/macros';
import FlowMediaAPI from 'dashboard/api/flowMedia';
import SettingsLayout from '../SettingsLayout.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

const route = useRoute();
const router = useRouter();
const store = useStore();
const { t } = useI18n();

// Cores por tipo de bloco, como no print da usuária: Início verde,
// Enviar Texto azul, Capturar Input rosa, Switch roxo, e assim por diante.
// Pastel em hex direto (dado por bloco, estilo inline): a paleta do tema
// substitui a padrão do Tailwind, então classes como bg-blue-100 e
// bg-amber-100 não existem e o bloco ficava preto no tema escuro. Pastel
// com letra escura nos dois temas.
const BLOCK_DEFS = [
  { type: 'start', group: 'start_end', bg: '#d1fae5', border: '#34d399', icon: 'i-lucide-play', chipText: '#047857' },
  { type: 'send_text', group: 'messages', bg: '#dbeafe', border: '#60a5fa', icon: 'i-lucide-message-square-text', chipText: '#1d4ed8' },
  { type: 'send_file', group: 'messages', bg: '#e0f2fe', border: '#38bdf8', icon: 'i-lucide-paperclip', chipText: '#0369a1' },
  { type: 'condition', group: 'actions', bg: '#fef3c7', border: '#fbbf24', icon: 'i-lucide-git-branch', chipText: '#b45309' },
  { type: 'switch', group: 'actions', bg: '#f3e8ff', border: '#c084fc', icon: 'i-lucide-split', chipText: '#7e22ce' },
  { type: 'delay', group: 'actions', bg: '#e0e7ff', border: '#818cf8', icon: 'i-lucide-clock', chipText: '#4338ca' },
  { type: 'change_status', group: 'actions', bg: '#ccfbf1', border: '#2dd4bf', icon: 'i-lucide-refresh-cw', chipText: '#0f766e' },
  { type: 'add_labels', group: 'actions', bg: '#fae8ff', border: '#e879f9', icon: 'i-lucide-tag', chipText: '#a21caf' },
  { type: 'remove_labels', group: 'actions', bg: '#fce7f3', border: '#f472b6', icon: 'i-lucide-tag-x', chipText: '#be185d' },
  { type: 'assign_agent', group: 'actions', bg: '#ccfbf1', border: '#2dd4bf', icon: 'i-lucide-user-plus', chipText: '#4338ca' },
  { type: 'unassign_agent', group: 'actions', bg: '#ccfbf1', border: '#2dd4bf', icon: 'i-lucide-user-x', chipText: '#4338ca' },
  { type: 'assign_team', group: 'actions', bg: '#cffafe', border: '#22d3ee', icon: 'i-lucide-users', chipText: '#0e7490' },
  { type: 'unassign_team', group: 'actions', bg: '#cffafe', border: '#22d3ee', icon: 'i-lucide-users', chipText: '#0e7490' },
  { type: 'resolve_conversation', group: 'actions', bg: '#dcfce7', border: '#4ade80', icon: 'i-lucide-check-circle-2', chipText: '#15803d' },
  { type: 'reopen_conversation', group: 'actions', bg: '#ecfccb', border: '#a3e635', icon: 'i-lucide-rotate-ccw', chipText: '#4d7c0f' },
  { type: 'snooze_conversation', group: 'actions', bg: '#ffedd5', border: '#fb923c', icon: 'i-lucide-alarm-clock', chipText: '#c2410c' },
  { type: 'send_private_note', group: 'messages', bg: '#fef3c7', border: '#fbbf24', icon: 'i-lucide-sticky-note', chipText: '#b45309' },
  { type: 'send_webhook', group: 'integrations', bg: '#ffe4e6', border: '#fb7185', icon: 'i-lucide-webhook', chipText: '#be123c' },
  { type: 'ai_agent', group: 'integrations', bg: '#ede9fe', border: '#a78bfa', icon: 'i-lucide-bot', chipText: '#6d28d9' },
  { type: 'wait_reply', group: 'actions', bg: '#fef9c3', border: '#facc15', icon: 'i-lucide-hourglass', chipText: '#a16207' },
  { type: 'capture_input', group: 'actions', bg: '#ede9fe', border: '#a78bfa', icon: 'i-lucide-keyboard', chipText: '#be185d' },
  { type: 'move_deal_stage', group: 'deals', bg: '#ffedd5', border: '#fb923c', icon: 'i-lucide-kanban-square', chipText: '#c2410c' },
  { type: 'create_deal', group: 'deals', bg: '#d1fae5', border: '#34d399', icon: 'i-lucide-handshake', chipText: '#047857' },
  { type: 'add_contact_labels', group: 'deals', bg: '#fae8ff', border: '#e879f9', icon: 'i-lucide-user-tag', chipText: '#a21caf' },
  { type: 'remove_contact_labels', group: 'deals', bg: '#fce7f3', border: '#f472b6', icon: 'i-lucide-user-x', chipText: '#be185d' },
  { type: 'notify_agent', group: 'deals', bg: '#fee2e2', border: '#f87171', icon: 'i-lucide-bell-ring', chipText: '#b91c1c' },
  { type: 'send_audio', group: 'messages', bg: '#cffafe', border: '#22d3ee', icon: 'i-lucide-audio-lines', chipText: '#0369a1' },
  { type: 'send_buttons', group: 'messages', bg: '#dcfce7', border: '#4ade80', icon: 'i-lucide-mouse-pointer-click', chipText: '#15803d' },
  { type: 'send_list', group: 'messages', bg: '#d1fae5', border: '#34d399', icon: 'i-lucide-list-checks', chipText: '#047857' },
  { type: 'set_variable', group: 'deals', bg: '#ede9fe', border: '#a78bfa', icon: 'i-lucide-variable', chipText: '#6d28d9' },
  { type: 'move_lead_column', group: 'leads', bg: '#ede9fe', border: '#a78bfa', icon: 'i-lucide-columns-3', chipText: '#6d28d9' },
  { type: 'remove_lead_column', group: 'leads', bg: '#f3e8ff', border: '#c084fc', icon: 'i-lucide-column-remove', chipText: '#7e22ce' },
  { type: 'win_deal', group: 'deals', bg: '#dcfce7', border: '#4ade80', icon: 'i-lucide-trophy', chipText: '#15803d' },
  { type: 'lose_deal', group: 'deals', bg: '#fee2e2', border: '#f87171', icon: 'i-lucide-circle-x', chipText: '#b91c1c' },
  { type: 'create_deal_task', group: 'deals', bg: '#fef3c7', border: '#fbbf24', icon: 'i-lucide-calendar-plus', chipText: '#b45309' },
  { type: 'add_deal_participant', group: 'deals', bg: '#cffafe', border: '#22d3ee', icon: 'i-lucide-user-plus', chipText: '#0e7490' },
  { type: 'assign_deal_agent', group: 'deals', bg: '#ccfbf1', border: '#2dd4bf', icon: 'i-lucide-user-check', chipText: '#0f766e' },
  { type: 'set_deal_priority', group: 'deals', bg: '#ffe4e6', border: '#fb7185', icon: 'i-lucide-flag', chipText: '#be123c' },
  { type: 'apply_sla', group: 'actions', bg: '#dbeafe', border: '#60a5fa', icon: 'i-lucide-timer', chipText: '#1d4ed8' },
  { type: 'run_macro', group: 'actions', bg: '#e0e7ff', border: '#818cf8', icon: 'i-lucide-zap', chipText: '#4338ca' },
  { type: 'set_conversation_priority', group: 'actions', bg: '#ffedd5', border: '#fb923c', icon: 'i-lucide-flag', chipText: '#c2410c' },
];

const TRIGGER_TYPES = [
  'conversation_created', 'message_received', 'message_sent',
  'conversation_status_changed', 'label_added',
  'deal_created', 'deal_moved_to_stage', 'deal_won', 'deal_lost',
  'lead_column_changed', 'deal_task_overdue',
  'webhook', 'manual',
];

const blockDef = type => BLOCK_DEFS.find(def => def.type === type) || BLOCK_DEFS[0];
const blockLabel = type => t(`CONVERSATION_FLOW.BLOCKS.${type.toUpperCase()}`);

const flow = ref({
  id: null,
  name: '',
  trigger_type: 'conversation_created',
  trigger_config: { keywords: [], keyword_operator: 'contains', only_unassigned: false, stage_id: '', pipeline_id: '', label: '', status: '', lead_column_id: '' },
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
const leadColumns = ref([]);
const slaPolicies = ref([]);
const macros = ref([]);
const flowMedia = ref([]);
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

// Paleta agrupada por seção, como no print de referência.
const PALETTE_GROUPS = ['messages', 'actions', 'leads', 'deals', 'integrations', 'start_end'];
const collapsedGroups = ref({});
// Proporções do print de referência: paleta estreita, quadro enorme,
// painel fininho. Os dois lados recolhem para o quadro crescer mais.
const paletteOpen = ref(true);
const panelOpen = ref(true);
watch(selectedUid, uid => { if (uid) panelOpen.value = true; });
const paletteGroups = computed(() =>
  PALETTE_GROUPS.map(group => ({
    group,
    defs: BLOCK_DEFS.filter(def => def.group === group),
  })).filter(section => section.defs.length)
);
const blockDesc = type => t(`CONVERSATION_FLOW.BLOCK_DESC.${type.toUpperCase()}`);

// Quadro livre: posição de cada bloco guardada no config (_x/_y),
// zoom e deslocamento só na tela.
const NODE_WIDTH = 224;
const NODE_HEIGHT = 86;
const zoom = ref(1);
const pan = ref({ x: 24, y: 24 });
const canvasRef = ref(null);
let dragState = null;

const ensurePositions = () => {
  steps.value.forEach((step, index) => {
    if (typeof step.config._x !== 'number' || typeof step.config._y !== 'number') {
      step.config._x = 320;
      step.config._y = 32 + index * 148;
    }
  });
};
const nodeStyle = step => ({
  left: `${step.config._x || 0}px`,
  top: `${step.config._y || 0}px`,
  width: `${NODE_WIDTH}px`,
});
const canvasStyle = computed(() => ({
  transform: `translate(${pan.value.x}px, ${pan.value.y}px) scale(${zoom.value})`,
}));
const zoomIn = () => { zoom.value = Math.min(1.6, +(zoom.value + 0.15).toFixed(2)); };
const zoomOut = () => { zoom.value = Math.max(0.35, +(zoom.value - 0.15).toFixed(2)); };
const fitCanvas = () => {
  if (!steps.value.length || !canvasRef.value) { zoom.value = 1; pan.value = { x: 24, y: 24 }; return; }
  const xs = steps.value.map(step => step.config._x || 0);
  const ys = steps.value.map(step => step.config._y || 0);
  const width = Math.max(...xs) + NODE_WIDTH - Math.min(...xs);
  const height = Math.max(...ys) + NODE_HEIGHT - Math.min(...ys);
  const rect = canvasRef.value.getBoundingClientRect();
  zoom.value = Math.max(0.35, Math.min(1.2, Math.min((rect.width - 48) / width, (rect.height - 48) / height)));
  pan.value = { x: 24 - Math.min(...xs) * zoom.value, y: 24 - Math.min(...ys) * zoom.value };
};

const startNodeDrag = (step, event) => {
  if (event.target.closest('button')) return;
  selectedUid.value = step.uid;
  dragState = { kind: 'node', step, startX: event.clientX, startY: event.clientY, origX: step.config._x || 0, origY: step.config._y || 0 };
  window.addEventListener('pointermove', onDragMove);
  window.addEventListener('pointerup', endDrag, { once: true });
};
const startPan = event => {
  if (event.target.closest('[data-node]') || event.target.closest('button')) return;
  dragState = { kind: 'pan', startX: event.clientX, startY: event.clientY, origX: pan.value.x, origY: pan.value.y };
  window.addEventListener('pointermove', onDragMove);
  window.addEventListener('pointerup', endDrag, { once: true });
};
const onDragMove = event => {
  if (!dragState) return;
  const dx = event.clientX - dragState.startX;
  const dy = event.clientY - dragState.startY;
  if (dragState.kind === 'node') {
    dragState.step.config._x = Math.round(dragState.origX + dx / zoom.value);
    dragState.step.config._y = Math.round(dragState.origY + dy / zoom.value);
  } else {
    pan.value = { x: dragState.origX + dx, y: dragState.origY + dy };
  }
};
const endDrag = () => {
  dragState = null;
  window.removeEventListener('pointermove', onDragMove);
};
const onPaletteDragStart = (type, event) => {
  event.dataTransfer.setData('text/plain', type);
  event.dataTransfer.effectAllowed = 'copy';
};
const onCanvasDrop = event => {
  const type = event.dataTransfer.getData('text/plain');
  if (!type || !BLOCK_DEFS.some(def => def.type === type)) return;
  if (type === 'start' && steps.value.some(step => step.block_type === 'start')) return;
  const rect = canvasRef.value.getBoundingClientRect();
  const x = Math.round((event.clientX - rect.left - pan.value.x) / zoom.value - NODE_WIDTH / 2);
  const y = Math.round((event.clientY - rect.top - pan.value.y) / zoom.value - 24);
  addBlock(type, { x, y });
};

// Ligações desenhadas: explícitas (condição/switch/próximo escolhido)
// têm xzinho para apagar; a ligação pela ordem é só desenho.
const links = computed(() => {
  const byUid = Object.fromEntries(steps.value.map(step => [step.uid, step]));
  const result = [];
  const push = (from, toUid, kind, label, caseIndex) => {
    const to = byUid[toUid];
    if (!to || to === from) return;
    const x1 = (from.config._x || 0) + NODE_WIDTH / 2;
    const y1 = (from.config._y || 0) + NODE_HEIGHT;
    const x2 = (to.config._x || 0) + NODE_WIDTH / 2;
    const y2 = to.config._y || 0;
    const bend = Math.max(42, Math.abs(y2 - y1) / 2);
    result.push({
      id: `${from.uid}-${kind}-${toUid}-${caseIndex ?? ''}`,
      fromUid: from.uid, kind, caseIndex, label,
      explicit: true,
      path: `M ${x1} ${y1} C ${x1} ${y1 + bend}, ${x2} ${y2 - bend}, ${x2} ${y2}`,
      midX: (x1 + x2) / 2, midY: (y1 + y2) / 2,
    });
  };
  steps.value.forEach((step, index) => {
    if (step.block_type === 'condition') {
      push(step, step.trueUid, 'true', t('CONVERSATION_FLOW.BUILDER.LINK_YES'));
      push(step, step.falseUid, 'false', t('CONVERSATION_FLOW.BUILDER.LINK_NO'));
      if (!step.trueUid && !step.falseUid && !step.config.no_next && index < steps.value.length - 1) {
        push(step, steps.value[index + 1].uid, 'order');
      }
    } else if (step.block_type === 'switch') {
      (step.config.cases || []).forEach((flowCase, caseIndex) =>
        push(step, flowCase.targetUid, 'case', `${caseIndex + 1}`, caseIndex));
    } else if (step.nextUid) {
      push(step, step.nextUid, 'next');
    } else if (!step.config.no_next && index < steps.value.length - 1) {
      push(step, steps.value[index + 1].uid, 'order');
    }
  });
  return result;
});
// Apagar a linhazinha desfaz de verdade: aquele caminho termina
// ali (no_next), não volta para a ordem sozinho.
const deleteLink = link => {
  const from = steps.value.find(step => step.uid === link.fromUid);
  if (!from) return;
  if (link.kind === 'true') { from.trueUid = ''; from.config.true_no_next = true; }
  else if (link.kind === 'false') { from.falseUid = ''; from.config.false_no_next = true; }
  else if (link.kind === 'next' || link.kind === 'order') { from.nextUid = ''; from.config.no_next = true; }
  else if (link.kind === 'case' && from.config.cases?.[link.caseIndex]) {
    from.config.cases[link.caseIndex].targetUid = '';
    from.config.cases[link.caseIndex].no_next = true;
  }
};

// Ligar arrastando a bolinha: pega a linha na bolinha de saída do
// bloco e solta em cima do bloco de destino.
const linkDrag = ref(null);
const canvasPoint = event => {
  const rect = canvasRef.value.getBoundingClientRect();
  return {
    x: (event.clientX - rect.left - pan.value.x) / zoom.value,
    y: (event.clientY - rect.top - pan.value.y) / zoom.value,
  };
};
const startLinkDrag = (step, kind, event, caseIndex) => {
  event.preventDefault();
  event.stopPropagation();
  selectedUid.value = step.uid;
  const point = canvasPoint(event);
  linkDrag.value = { fromUid: step.uid, kind, caseIndex, x: point.x, y: point.y, targetUid: null };
  window.addEventListener('pointermove', onLinkDragMove);
  window.addEventListener('pointerup', endLinkDrag, { once: true });
};
const onLinkDragMove = event => {
  if (!linkDrag.value) return;
  const point = canvasPoint(event);
  linkDrag.value.x = point.x;
  linkDrag.value.y = point.y;
  const node = document.elementFromPoint(event.clientX, event.clientY)?.closest('[data-node]');
  const uid = node?.dataset.uid;
  linkDrag.value.targetUid = uid && uid !== linkDrag.value.fromUid ? uid : null;
};
const endLinkDrag = () => {
  window.removeEventListener('pointermove', onLinkDragMove);
  const drag = linkDrag.value;
  linkDrag.value = null;
  if (!drag?.targetUid) return;
  const from = steps.value.find(step => step.uid === drag.fromUid);
  if (!from) return;
  if (drag.kind === 'true') { from.trueUid = drag.targetUid; delete from.config.true_no_next; }
  else if (drag.kind === 'false') { from.falseUid = drag.targetUid; delete from.config.false_no_next; }
  else if (drag.kind === 'case' && from.config.cases?.[drag.caseIndex]) {
    from.config.cases[drag.caseIndex].targetUid = drag.targetUid;
    delete from.config.cases[drag.caseIndex].no_next;
  } else { from.nextUid = drag.targetUid; delete from.config.no_next; }
};
const linkDragPath = computed(() => {
  if (!linkDrag.value) return '';
  const from = steps.value.find(step => step.uid === linkDrag.value.fromUid);
  if (!from) return '';
  const offset = linkDrag.value.kind === 'true' ? -56 : linkDrag.value.kind === 'false' ? 56 : 0;
  const x1 = (from.config._x || 0) + NODE_WIDTH / 2 + offset;
  const y1 = (from.config._y || 0) + NODE_HEIGHT;
  const { x: x2, y: y2 } = linkDrag.value;
  const bend = Math.max(42, Math.abs(y2 - y1) / 2);
  return `M ${x1} ${y1} C ${x1} ${y1 + bend}, ${x2} ${y2 - bend}, ${x2} ${y2}`;
});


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
      return { operator: 'contains', value: '', source: 'received' };
    case 'switch':
      return { source: 'received', cases: [{ operator: 'contains', value: '', targetUid: '' }] };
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
      return { agent_name: '', prompt: '', limits: '', model: '', exclude_stage_id: '', exclude_lead_column_id: '', stop_keyword: '', transfer_agent_id: '', transfer_team_id: '' };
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
    case 'send_buttons':
      return { text: '', options: [{ title: '' }, { title: '' }], wait_reply: true, field: 'resposta', timeout_minutes: 0, timeout_action: 'resolve', timeout_message: '', timeout_next_step_id: '' };
    case 'move_lead_column':
      return { column: '' };
    case 'lose_deal':
      return { lost_reason: '' };
    case 'create_deal_task':
      return { title: '', due_in_hours: 24 };
    case 'add_deal_participant':
    case 'assign_deal_agent':
      return { agent_id: '' };
    case 'set_deal_priority':
    case 'set_conversation_priority':
      return { priority: 'high' };
    case 'apply_sla':
      return { sla_policy_id: '' };
    case 'run_macro':
      return { macro_id: '' };
    case 'send_list':
      return { text: '', options: [{ title: '' }, { title: '' }, { title: '' }, { title: '' }], wait_reply: true, field: 'resposta', timeout_minutes: 0, timeout_action: 'resolve', timeout_message: '', timeout_next_step_id: '' };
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

const addBlock = (type, position) => {
  const step = newStep(type);
  const maxY = steps.value.reduce((max, item) => Math.max(max, item.config._y || 0), -116);
  step.config._x = position ? position.x : 320;
  step.config._y = position ? position.y : maxY + 148;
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
  steps.value.forEach(step => {
    if (step.nextUid === removed.uid) step.nextUid = '';
    if (step.trueUid === removed.uid) step.trueUid = '';
    if (step.falseUid === removed.uid) step.falseUid = '';
    (step.config.cases || []).forEach(flowCase => {
      if (flowCase.targetUid === removed.uid) flowCase.targetUid = '';
    });
  });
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
      return config.value ? `${t(`CONVERSATION_FLOW.BUILDER.OP_${(config.operator || 'contains').toUpperCase()}`)} "${config.value}"` : '';
    case 'send_buttons':
    case 'send_list':
      return config.text || (config.options || []).map(option => option.title).filter(Boolean).join(' | ');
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
      return config.agent_name || config.prompt || '';
    case 'run_macro': {
      const macro = macros.value.find(item => String(item.id) === String(config.macro_id));
      return macro ? macro.name : '';
    }
    case 'change_status':
      return config.status ? t(`CONVERSATION_FLOW.BUILDER.STATUS_${config.status.toUpperCase()}`) : '';
    case 'start': {
      const inbox = inboxes.value.find(item => String(item.id) === String(flow.value.inbox_id));
      return `${t(`CONVERSATION_FLOW.TRIGGERS.${flow.value.trigger_type.toUpperCase()}`)} · ${inbox ? inbox.name : t('CONVERSATION_FLOW.BUILDER.ALL_INBOXES')}`;
    }
    case 'assign_agent': {
      const agent = agents.value.find(item => String(item.id) === String(config.agent_id));
      return agent ? agent.name : (config.agent_id ? `ID ${config.agent_id}` : '');
    }
    case 'assign_team': {
      const team = teams.value.find(item => String(item.id) === String(config.team_id));
      return team ? team.name : '';
    }
    case 'capture_input':
      return config.field ? `{{${config.field}}}` : '';
    case 'set_variable':
      return config.field ? `${config.field} = ${config.value || ''}` : '';
    case 'add_labels':
    case 'remove_labels':
    case 'add_contact_labels':
    case 'remove_contact_labels':
      return (config.labels || []).join(', ');
    case 'move_deal_stage': {
      if (config.next_stage) return t('CONVERSATION_FLOW.BUILDER.NEXT_STAGE');
      const stage = allStages.value.find(item => String(item.id) === String(config.stage_id));
      return stage ? `${stage.pipelineName} · ${stage.name}` : '';
    }
    case 'create_deal': {
      const pipeline = pipelines.value.find(item => String(item.id) === String(config.pipeline_id));
      return pipeline ? pipeline.name : (config.name || '');
    }
    case 'notify_agent':
      return config.message || '';
    case 'send_audio':
      return config.file_name || '';
    case 'move_lead_column': {
      if (!config.column) return '';
      if (String(config.column).startsWith('custom:')) {
        const column = leadColumns.value.find(item => String(item.id) === String(config.column).slice(7));
        return column ? column.name : '';
      }
      return t(`CONVERSATION_FLOW.BUILDER.STATUS_${String(config.column).toUpperCase()}`);
    }
    case 'lose_deal':
      return config.lost_reason || '';
    case 'create_deal_task':
      return config.title || '';
    case 'add_deal_participant':
    case 'assign_deal_agent': {
      const agent = agents.value.find(item => String(item.id) === String(config.agent_id));
      return agent ? agent.name : '';
    }
    case 'set_deal_priority':
    case 'set_conversation_priority':
      return config.priority ? t(`CONVERSATION_FLOW.BUILDER.PRIORITY_${String(config.priority).toUpperCase()}`) : '';
    case 'apply_sla': {
      const policy = slaPolicies.value.find(item => String(item.id) === String(config.sla_policy_id));
      return policy ? policy.name : '';
    }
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

const onLibraryFileSelected = async (step, event) => {
  const file = event.target.files?.[0];
  if (!file) return;
  uploading.value = true;
  try {
    const upload = new DirectUpload(file, getDirectUploadUrl(), setDirectUploadAuthHeaders());
    const blob = await new Promise((resolve, reject) => {
      upload.create((error, result) => (error ? reject(error) : resolve(result)));
    });
    const { data } = await FlowMediaAPI.create({ name: file.name, blob_signed_id: blob.signed_id });
    const saved = data.payload || data;
    flowMedia.value = [...flowMedia.value, saved];
    step.config.flow_media_id = saved.id;
    step.config.file_name = saved.name;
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
    ensurePositions();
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
      trigger_config: { keywords: [], keyword_operator: 'contains', only_unassigned: false, stage_id: '', pipeline_id: '', label: '', status: '', lead_column_id: '', ...(payload.trigger_config || {}) },
      inbox_id: payload.inbox_id,
      active: payload.active,
      webhook_token: payload.webhook_token,
    };
    steps.value = (payload.steps || []).map(step => {
      const config = step.config || defaultConfig(step.block_type);
      if (['send_buttons', 'send_list'].includes(step.block_type) && !Array.isArray(config.options)) {
        config.options = [{ title: '' }, { title: '' }];
      }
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
    ensurePositions();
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
    if (true) {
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
  LeadColumnsAPI.get().then(({ data }) => { leadColumns.value = data.payload || []; }).catch(() => {});
  SlaAPI.get().then(({ data }) => { slaPolicies.value = data.payload || []; }).catch(() => {});
  MacrosAPI.get().then(({ data }) => { macros.value = data.payload || []; }).catch(() => {});
  FlowMediaAPI.get().then(({ data }) => { flowMedia.value = data.payload || []; }).catch(() => {});
  loadFlow();
});
</script>

<template>
  <SettingsLayout>
    <!-- Topo como no print: voltar, nome do fluxo, Ativo/Inativo e Salvar -->
    <div class="mb-2 flex flex-wrap items-center gap-2">
      <button
        type="button"
        class="flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-n-slate-11 transition hover:bg-n-alpha-2 hover:text-n-slate-12"
        :title="t('CONVERSATION_FLOW.BUILDER.BACK')"
        @click="goBack"
      >
        <Icon icon="i-lucide-arrow-left" class="size-5" />
      </button>
      <div class="min-w-0 flex-1">
        <input
          v-model="flow.name"
          type="text"
          class="w-full max-w-md truncate rounded-lg border border-transparent bg-transparent px-1 py-0.5 text-base font-bold text-n-slate-12 outline-none transition hover:border-n-strong focus:border-n-brand"
          :placeholder="t('CONVERSATION_FLOW.BUILDER.FLOW_NAME_PLACEHOLDER')"
        />
        <p class="truncate px-1 text-xs text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.DESCRIPTION') }}
        </p>
      </div>
      <button
        type="button"
        class="flex h-8 w-8 shrink-0 items-center justify-center rounded-lg text-n-slate-11 transition hover:bg-n-alpha-2 hover:text-n-slate-12"
        :title="t('CONVERSATION_FLOW.BUILDER.TOGGLE_PALETTE')"
        @click="paletteOpen = !paletteOpen"
      >
        <Icon :icon="paletteOpen ? 'i-lucide-panel-left-close' : 'i-lucide-panel-left-open'" class="size-4" />
      </button>
      <button
        type="button"
        class="flex h-8 w-8 shrink-0 items-center justify-center rounded-lg text-n-slate-11 transition hover:bg-n-alpha-2 hover:text-n-slate-12"
        :title="t('CONVERSATION_FLOW.BUILDER.TOGGLE_PANEL')"
        @click="panelOpen = !panelOpen"
      >
        <Icon :icon="panelOpen ? 'i-lucide-panel-right-close' : 'i-lucide-panel-right-open'" class="size-4" />
      </button>
      <label class="flex shrink-0 items-center gap-1.5 text-xs font-medium text-n-slate-11">
        {{ t('CONVERSATION_FLOW.BUILDER.INBOX') }}
        <select
          v-model="flow.inbox_id"
          class="max-w-44 rounded-lg border border-n-strong bg-n-background px-2 py-1.5 text-xs font-semibold text-n-slate-12"
        >
          <option :value="null">{{ t('CONVERSATION_FLOW.BUILDER.ALL_INBOXES') }}</option>
          <option v-for="inbox in inboxes" :key="inbox.id" :value="inbox.id">{{ inbox.name }}</option>
        </select>
      </label>
      <button
        type="button"
        class="flex shrink-0 items-center gap-1.5 rounded-full px-3 py-1.5 text-xs font-semibold transition"
        :class="flow.active ? 'bg-green-100 text-green-700 dark:bg-green-900/40 dark:text-green-300' : 'bg-n-alpha-2 text-n-slate-11'"
        @click="flow.active = !flow.active"
      >
        <span class="h-2 w-2 rounded-full" :class="flow.active ? 'bg-green-500' : 'bg-n-slate-10'" />
        {{ flow.active ? t('CONVERSATION_FLOW.BUILDER.ACTIVE') : t('CONVERSATION_FLOW.BUILDER.INACTIVE') }}
      </button>
      <button
        type="button"
        :disabled="saving"
        class="shrink-0 rounded-lg bg-n-blue-9 px-5 py-2 text-sm font-semibold text-white shadow-sm transition hover:bg-n-blue-10 disabled:opacity-50"
        @click="saveFlow"
      >
        {{ saving ? t('CONVERSATION_FLOW.BUILDER.SAVING') : t('CONVERSATION_FLOW.BUILDER.SAVE') }}
      </button>
    </div>

    <div class="flex flex-col gap-1.5 lg:h-[calc(100dvh-8rem)] lg:flex-row">
      <!-- Paleta de blocos agrupada por seção, cartões pastel -->
      <div v-show="paletteOpen" class="w-full shrink-0 lg:w-44 lg:overflow-y-auto lg:pr-1 xl:w-48">
        <div v-for="section in paletteGroups" :key="section.group" class="mb-2">
          <button
            type="button"
            class="mb-1.5 flex w-full items-center gap-1.5 px-1 text-xs font-semibold text-n-slate-12"
            @click="collapsedGroups[section.group] = !collapsedGroups[section.group]"
          >
            <Icon icon="i-lucide-sparkles" class="size-3.5 text-n-slate-10" />
            <span class="flex-1 text-left">{{ t(`CONVERSATION_FLOW.GROUPS.${section.group.toUpperCase()}`) }}</span>
            <Icon :icon="collapsedGroups[section.group] ? 'i-lucide-chevron-down' : 'i-lucide-chevron-up'" class="size-3.5 text-n-slate-10" />
          </button>
          <div v-if="!collapsedGroups[section.group]" class="grid grid-cols-2 gap-1.5 sm:grid-cols-3 lg:grid-cols-1">
            <button
              v-for="def in section.defs"
              :key="def.type"
              type="button"
              draggable="true"
              :disabled="def.type === 'start' && steps.some(step => step.block_type === 'start')"
              class="flex items-start gap-1.5 rounded-lg border px-2 py-1.5 text-left shadow-sm transition hover:shadow disabled:opacity-40"
              :style="{ backgroundColor: def.bg, borderColor: def.border }"
              @click="addBlock(def.type)"
              @dragstart="onPaletteDragStart(def.type, $event)"
            >
              <Icon :icon="def.icon" class="mt-0.5 size-4 shrink-0 text-slate-800" />
              <span class="min-w-0">
                <span class="block truncate text-xs font-semibold text-slate-900">{{ blockLabel(def.type) }}</span>
                <span class="block truncate text-[11px] text-slate-600">{{ blockDesc(def.type) }}</span>
              </span>
            </button>
          </div>
        </div>
        <p class="rounded-xl border border-n-blue-6 bg-n-blue-2 px-3 py-2 text-[11px] leading-snug text-n-blue-11">
          {{ t('CONVERSATION_FLOW.BUILDER.PALETTE_TIP') }}
        </p>
      </div>

      <!-- Quadro pontilhado com blocos arrastáveis e ligações curvas.
           Posição/zoom/pontinhos são dinâmicos: exceção documentada de
           estilo inline, só geometria do quadro. -->
      <div
        ref="canvasRef"
        class="relative h-[68dvh] min-w-0 flex-1 touch-none overflow-hidden rounded-2xl border border-n-strong bg-slate-50 dark:bg-slate-900 lg:h-auto"
        style="background-image: radial-gradient(circle, rgb(100 116 139 / 0.35) 1px, transparent 1px); background-size: 22px 22px"
        @pointerdown="startPan"
        @dragover.prevent
        @drop.prevent="onCanvasDrop"
      >
        <div class="absolute left-0 top-0 h-full w-full origin-top-left" :style="canvasStyle">
          <svg class="pointer-events-none absolute left-0 top-0 h-[4000px] w-[4000px] overflow-visible">
            <path
              v-if="linkDrag"
              :d="linkDragPath"
              fill="none"
              stroke="rgb(37 99 235)"
              stroke-width="2"
              stroke-dasharray="5 4"
            />
            <path
              v-for="link in links"
              :key="link.id"
              :d="link.path"
              fill="none"
              stroke="rgb(100 116 139 / 0.65)"
              stroke-width="1.6"
            />
          </svg>
          <template v-for="link in links" :key="`x-${link.id}`">
            <button
              v-if="link.explicit"
              type="button"
              class="absolute z-10 flex h-5 w-5 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full border border-slate-300 bg-white text-[10px] leading-none text-slate-500 shadow-sm transition hover:border-red-300 hover:text-red-600"
              :style="{ left: `${link.midX}px`, top: `${link.midY}px` }"
              :title="t('CONVERSATION_FLOW.BUILDER.DELETE_LINK')"
              @click.stop="deleteLink(link)"
            >
              ✕
            </button>
            <span
              v-else-if="link.label"
              class="absolute z-10 -translate-x-1/2 -translate-y-1/2 rounded-full bg-white px-1.5 py-0.5 text-[10px] font-semibold text-slate-500 shadow-sm dark:bg-slate-800"
              :style="{ left: `${link.midX}px`, top: `${link.midY}px` }"
            >
              {{ link.label }}
            </span>
          </template>

          <div
            v-for="(step, index) in steps"
            :key="step.uid"
            data-node
            :data-uid="step.uid"
            role="button"
            tabindex="0"
            :class="[
              'absolute cursor-grab select-none rounded-xl border-2 px-3 py-2.5 shadow-sm transition-shadow active:cursor-grabbing',
              selectedUid === step.uid ? 'shadow-md ring-2 ring-n-blue-8/60' : '',
              linkDrag?.targetUid === step.uid ? 'ring-4 ring-green-400/70' : '',
            ]"
            :style="{ ...nodeStyle(step), backgroundColor: blockDef(step.block_type).bg, borderColor: blockDef(step.block_type).border }"
            @pointerdown="startNodeDrag(step, $event)"
            @click="selectedUid = step.uid"
            @keydown.enter="selectedUid = step.uid"
          >
            <span class="absolute -top-1.5 left-1/2 h-3 w-3 -translate-x-1/2 rounded-full border-2 border-white bg-slate-400 shadow" aria-hidden="true" />
            <template v-if="step.block_type === 'condition'">
              <button
                type="button"
                class="absolute -bottom-2.5 left-1/2 z-10 flex h-5 -translate-x-[calc(100%+14px)] cursor-crosshair items-center gap-1 rounded-full border border-green-300 bg-green-500 px-1.5 text-[10px] font-bold text-white shadow transition hover:scale-110"
                :title="t('CONVERSATION_FLOW.BUILDER.LINK_DRAG_HINT')"
                @pointerdown="startLinkDrag(step, 'true', $event)"
              >
                {{ t('CONVERSATION_FLOW.BUILDER.LINK_YES') }}
              </button>
              <button
                type="button"
                class="absolute -bottom-2.5 left-1/2 z-10 flex h-5 translate-x-[14px] cursor-crosshair items-center gap-1 rounded-full border border-red-300 bg-red-500 px-1.5 text-[10px] font-bold text-white shadow transition hover:scale-110"
                :title="t('CONVERSATION_FLOW.BUILDER.LINK_DRAG_HINT')"
                @pointerdown="startLinkDrag(step, 'false', $event)"
              >
                {{ t('CONVERSATION_FLOW.BUILDER.LINK_NO') }}
              </button>
            </template>
            <button
              v-else-if="step.block_type !== 'switch'"
              type="button"
              class="absolute -bottom-2 left-1/2 z-10 h-4 w-4 -translate-x-1/2 cursor-crosshair rounded-full border-2 border-white bg-n-blue-9 shadow transition hover:scale-125"
              :title="t('CONVERSATION_FLOW.BUILDER.LINK_DRAG_HINT')"
              @pointerdown="startLinkDrag(step, 'next', $event)"
            />
            <button
              v-if="selectedUid === step.uid"
              type="button"
              class="absolute -right-2 -top-2 z-10 flex h-6 w-6 items-center justify-center rounded-full bg-red-500 text-xs font-bold text-white shadow transition hover:bg-red-600"
              :title="t('CONVERSATION_FLOW.BUILDER.DELETE')"
              @click.stop="removeStep(index)"
            >
              ✕
            </button>
            <div class="flex items-center gap-2">
              <Icon :icon="blockDef(step.block_type).icon" class="size-4 shrink-0 text-slate-800" />
              <p class="min-w-0 flex-1 truncate text-sm font-semibold text-slate-900">
                {{ blockLabel(step.block_type) }}
              </p>
              <span class="shrink-0 rounded-full bg-white/80 px-1.5 py-0.5 text-[10px] font-bold text-slate-600">
                {{ index + 1 }}
              </span>
            </div>
            <p v-if="stepSummary(step)" class="mt-1 line-clamp-2 break-words text-xs text-slate-700">
              {{ stepSummary(step) }}
            </p>
            <ul v-if="step.block_type === 'switch'" class="mt-1 space-y-0.5">
              <li
                v-for="(flowCase, caseIndex) in step.config.cases || []"
                :key="caseIndex"
                class="flex items-center gap-1.5 truncate text-xs text-slate-700"
              >
                <span class="h-1.5 w-1.5 shrink-0 rounded-full bg-violet-500" />
                <span class="min-w-0 flex-1 truncate">{{ t('CONVERSATION_FLOW.BUILDER.CASE') }} {{ caseIndex + 1 }}<span v-if="flowCase.value">: {{ flowCase.value }}</span></span>
                <button
                  type="button"
                  class="h-3.5 w-3.5 shrink-0 cursor-crosshair rounded-full border-2 border-white bg-violet-500 shadow transition hover:scale-125"
                  :title="t('CONVERSATION_FLOW.BUILDER.LINK_DRAG_HINT')"
                  @pointerdown="startLinkDrag(step, 'case', $event, caseIndex)"
                />
              </li>
            </ul>
            <div class="mt-1.5 flex items-center gap-1">
              <button type="button" class="rounded px-1 text-[10px] text-slate-500 transition hover:bg-white/70 hover:text-slate-900" :title="t('CONVERSATION_FLOW.BUILDER.MOVE_UP')" @click.stop="moveStep(index, -1)">▲</button>
              <button type="button" class="rounded px-1 text-[10px] text-slate-500 transition hover:bg-white/70 hover:text-slate-900" :title="t('CONVERSATION_FLOW.BUILDER.MOVE_DOWN')" @click.stop="moveStep(index, 1)">▼</button>
            </div>
          </div>
          <p v-if="!steps.length" class="absolute left-1/2 top-24 -translate-x-1/2 rounded-2xl border border-dashed border-n-strong bg-n-background px-6 py-4 text-center text-sm text-n-slate-11">
            {{ t('CONVERSATION_FLOW.BUILDER.EMPTY_CANVAS') }}
          </p>
        </div>

        <div class="absolute bottom-3 left-3 z-20 flex flex-col overflow-hidden rounded-lg border border-n-strong bg-n-background shadow-sm">
          <button type="button" class="flex h-8 w-8 items-center justify-center text-n-slate-11 transition hover:bg-n-alpha-2" :title="t('CONVERSATION_FLOW.BUILDER.ZOOM_IN')" @click="zoomIn">
            <Icon icon="i-lucide-plus" class="size-4" />
          </button>
          <button type="button" class="flex h-8 w-8 items-center justify-center border-t border-n-strong text-n-slate-11 transition hover:bg-n-alpha-2" :title="t('CONVERSATION_FLOW.BUILDER.ZOOM_OUT')" @click="zoomOut">
            <Icon icon="i-lucide-minus" class="size-4" />
          </button>
          <button type="button" class="flex h-8 w-8 items-center justify-center border-t border-n-strong text-n-slate-11 transition hover:bg-n-alpha-2" :title="t('CONVERSATION_FLOW.BUILDER.ZOOM_FIT')" @click="fitCanvas">
            <Icon icon="i-lucide-maximize" class="size-4" />
          </button>
        </div>
      </div>

      <!-- Painel do bloco selecionado -->
      <div v-show="panelOpen" class="w-full shrink-0 lg:w-60 lg:overflow-y-auto lg:pr-1 xl:w-64">
        <div v-if="!selectedStep" class="rounded-2xl border border-n-strong bg-n-background p-4">
          <div class="flex flex-col items-center gap-2 py-6 text-center">
            <Icon icon="i-lucide-mouse-pointer-click" class="size-8 text-n-slate-10" />
            <p class="text-sm text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.SELECT_BLOCK') }}</p>
          </div>
          <p class="mb-2 text-xs font-semibold uppercase tracking-wide text-n-slate-11">
            {{ t('CONVERSATION_FLOW.BUILDER.FLOW_SETTINGS') }}
          </p>
          <div class="mb-4 flex flex-col gap-3">

      <label class="w-full">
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
      <label class="w-full">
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

    </div>

    <div class="mb-4 flex flex-col gap-3">
      <label v-if="['message_received', 'message_sent'].includes(flow.trigger_type)" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.KEYWORDS') }}</span>
        <input v-model="keywordsText" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.KEYWORDS_PLACEHOLDER')" />
      </label>
      <label v-if="['message_received', 'message_sent'].includes(flow.trigger_type)" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.KEYWORD_OPERATOR') }}</span>
        <select v-model="flow.trigger_config.keyword_operator" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
          <option value="contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_CONTAINS') }}</option>
          <option value="equals">{{ t('CONVERSATION_FLOW.BUILDER.OP_EQUALS') }}</option>
          <option value="starts_with">{{ t('CONVERSATION_FLOW.BUILDER.OP_STARTS_WITH') }}</option>
          <option value="ends_with">{{ t('CONVERSATION_FLOW.BUILDER.OP_ENDS_WITH') }}</option>
          <option value="not_contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_NOT_CONTAINS') }}</option>
        </select>
      </label>
      <label v-if="flow.trigger_type === 'deal_moved_to_stage'" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.STAGE') }}</span>
        <select v-model="flow.trigger_config.stage_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
          <option value="">{{ t('CONVERSATION_FLOW.BUILDER.ANY_STAGE') }}</option>
          <option v-for="stage in allStages" :key="stage.id" :value="stage.id">{{ stage.pipelineName }} · {{ stage.name }}</option>
        </select>
      </label>
      <label v-if="flow.trigger_type === 'label_added'" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LABEL') }}</span>
        <input v-model="flow.trigger_config.label" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
      </label>
      <label v-if="flow.trigger_type === 'lead_column_changed'" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LEAD_COLUMN') }}</span>
        <select v-model="flow.trigger_config.lead_column_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
          <option value="">{{ t('CONVERSATION_FLOW.BUILDER.ANY_COLUMN') }}</option>
          <option v-for="column in leadColumns" :key="column.id" :value="column.id">{{ column.name }}</option>
        </select>
      </label>
      <label v-if="flow.trigger_type === 'conversation_status_changed'" class="w-full">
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
      class="mb-4 rounded-xl border border-n-brand/30 bg-n-brand/5 p-3"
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
        </div>
        <div v-else class="rounded-2xl border border-n-strong bg-n-background p-4">
          <div class="mb-3 flex items-center gap-2">
            <span class="flex h-8 w-8 items-center justify-center rounded-lg" :style="{ backgroundColor: blockDef(selectedStep.block_type).bg, color: blockDef(selectedStep.block_type).chipText }">
              <Icon :icon="blockDef(selectedStep.block_type).icon" class="size-4" />
            </span>
            <p class="text-sm font-semibold text-n-slate-12">{{ stepTitle(selectedStep) }}</p>
          </div>
          <template v-if="selectedStep.block_type === 'start'">
            <div class="mb-4 flex flex-col gap-3">

      <label class="w-full">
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
      <label class="w-full">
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

    </div>

    <div class="mb-4 flex flex-col gap-3">
      <label v-if="['message_received', 'message_sent'].includes(flow.trigger_type)" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.KEYWORDS') }}</span>
        <input v-model="keywordsText" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.KEYWORDS_PLACEHOLDER')" />
      </label>
      <label v-if="['message_received', 'message_sent'].includes(flow.trigger_type)" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.KEYWORD_OPERATOR') }}</span>
        <select v-model="flow.trigger_config.keyword_operator" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
          <option value="contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_CONTAINS') }}</option>
          <option value="equals">{{ t('CONVERSATION_FLOW.BUILDER.OP_EQUALS') }}</option>
          <option value="starts_with">{{ t('CONVERSATION_FLOW.BUILDER.OP_STARTS_WITH') }}</option>
          <option value="ends_with">{{ t('CONVERSATION_FLOW.BUILDER.OP_ENDS_WITH') }}</option>
          <option value="not_contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_NOT_CONTAINS') }}</option>
        </select>
      </label>
      <label v-if="flow.trigger_type === 'deal_moved_to_stage'" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.STAGE') }}</span>
        <select v-model="flow.trigger_config.stage_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
          <option value="">{{ t('CONVERSATION_FLOW.BUILDER.ANY_STAGE') }}</option>
          <option v-for="stage in allStages" :key="stage.id" :value="stage.id">{{ stage.pipelineName }} · {{ stage.name }}</option>
        </select>
      </label>
      <label v-if="flow.trigger_type === 'label_added'" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LABEL') }}</span>
        <input v-model="flow.trigger_config.label" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
      </label>
      <label v-if="flow.trigger_type === 'lead_column_changed'" class="w-full">
        <span class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LEAD_COLUMN') }}</span>
        <select v-model="flow.trigger_config.lead_column_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
          <option value="">{{ t('CONVERSATION_FLOW.BUILDER.ANY_COLUMN') }}</option>
          <option v-for="column in leadColumns" :key="column.id" :value="column.id">{{ column.name }}</option>
        </select>
      </label>
      <label v-if="flow.trigger_type === 'conversation_status_changed'" class="w-full">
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
      class="mb-4 rounded-xl border border-n-brand/30 bg-n-brand/5 p-3"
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
          </template>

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
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.MEDIA_LIBRARY') }}</label>
            <select v-model="selectedStep.config.flow_media_id" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.MEDIA_LIBRARY_NONE') }}</option>
              <option v-for="media in flowMedia" :key="media.id" :value="media.id">{{ media.name }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">
              {{ t('CONVERSATION_FLOW.BUILDER.MEDIA_LIBRARY_UPLOAD') }}
            </label>
            <input type="file" :accept="mediaAccept(selectedStep)" class="w-full text-sm" @change="onLibraryFileSelected(selectedStep, $event)" />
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
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CONDITION_SOURCE') }}</label>
            <select v-model="selectedStep.config.source" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="received">{{ t('CONVERSATION_FLOW.BUILDER.SOURCE_RECEIVED') }}</option>
              <option value="sent">{{ t('CONVERSATION_FLOW.BUILDER.SOURCE_SENT') }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CONDITION_OP') }}</label>
            <select v-model="selectedStep.config.operator" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_CONTAINS') }}</option>
              <option value="equals">{{ t('CONVERSATION_FLOW.BUILDER.OP_EQUALS') }}</option>
              <option value="starts_with">{{ t('CONVERSATION_FLOW.BUILDER.OP_STARTS_WITH') }}</option>
              <option value="ends_with">{{ t('CONVERSATION_FLOW.BUILDER.OP_ENDS_WITH') }}</option>
              <option value="not_contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_NOT_CONTAINS') }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CONDITION_VALUE') }}</label>
            <input v-model="selectedStep.config.value" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.IF_TRUE') }}</label>
            <select v-model="selectedStep.trueUid" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" @change="delete selectedStep.config.true_no_next">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.NEXT_IN_ORDER') }}</option>
              <option v-for="step in steps" :key="step.uid" :value="step.uid">{{ stepTitle(step) }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.IF_FALSE') }}</label>
            <select v-model="selectedStep.falseUid" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" @change="delete selectedStep.config.false_no_next">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.NEXT_IN_ORDER') }}</option>
              <option v-for="step in steps" :key="step.uid" :value="step.uid">{{ stepTitle(step) }}</option>
            </select>
          </template>

          <template v-if="selectedStep.block_type === 'switch'">
            <p class="mb-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.SWITCH_HELP') }}</p>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CONDITION_SOURCE') }}</label>
            <select v-model="selectedStep.config.source" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="received">{{ t('CONVERSATION_FLOW.BUILDER.SOURCE_RECEIVED') }}</option>
              <option value="sent">{{ t('CONVERSATION_FLOW.BUILDER.SOURCE_SENT') }}</option>
            </select>
            <div v-for="(flowCase, caseIndex) in selectedStep.config.cases" :key="caseIndex" class="mb-3 rounded-lg border border-n-strong p-3">
              <select v-model="flowCase.operator" class="mb-2 w-full rounded-lg border border-n-strong bg-n-background px-2 py-1.5 text-sm text-n-slate-12">
                <option value="contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_CONTAINS') }}</option>
                <option value="equals">{{ t('CONVERSATION_FLOW.BUILDER.OP_EQUALS') }}</option>
                <option value="starts_with">{{ t('CONVERSATION_FLOW.BUILDER.OP_STARTS_WITH') }}</option>
                <option value="ends_with">{{ t('CONVERSATION_FLOW.BUILDER.OP_ENDS_WITH') }}</option>
                <option value="not_contains">{{ t('CONVERSATION_FLOW.BUILDER.OP_NOT_CONTAINS') }}</option>
              </select>
              <input v-model="flowCase.value" type="text" class="mb-2 w-full rounded-lg border border-n-strong bg-n-background px-2 py-1.5 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.CASE_VALUE')" />
              <select v-model="flowCase.targetUid" class="mb-2 w-full rounded-lg border border-n-strong bg-n-background px-2 py-1.5 text-sm text-n-slate-12" @change="delete flowCase.no_next">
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
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_AGENT_NAME') }}</label>
            <input v-model="selectedStep.config.agent_name" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.AI_AGENT_NAME_PLACEHOLDER')" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_PROMPT') }}</label>
            <textarea v-model="selectedStep.config.prompt" rows="4" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.AI_PROMPT_PLACEHOLDER')" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_LIMITS') }}</label>
            <textarea v-model="selectedStep.config.limits" rows="3" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.AI_LIMITS_PLACEHOLDER')" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_MODEL') }}</label>
            <input v-model="selectedStep.config.model" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.AI_MODEL_PLACEHOLDER')" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_EXCLUDE_STAGE') }}</label>
            <select v-model="selectedStep.config.exclude_stage_id" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.AI_ATTENDS_ALL') }}</option>
              <option v-for="stage in allStages" :key="stage.id" :value="stage.id">{{ stage.pipelineName }} · {{ stage.name }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_EXCLUDE_COLUMN') }}</label>
            <select v-model="selectedStep.config.exclude_lead_column_id" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.AI_ATTENDS_ALL') }}</option>
              <option v-for="column in leadColumns" :key="column.id" :value="column.id">{{ column.name }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_STOP_KEYWORD') }}</label>
            <input v-model="selectedStep.config.stop_keyword" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.AI_STOP_KEYWORD_PLACEHOLDER')" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_TRANSFER_AGENT') }}</label>
            <select v-model="selectedStep.config.transfer_agent_id" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
              <option v-for="agent in agents" :key="agent.id" :value="agent.id">{{ agent.name }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_TRANSFER_TEAM') }}</label>
            <select v-model="selectedStep.config.transfer_team_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
              <option v-for="team in teams" :key="team.id" :value="team.id">{{ team.name }}</option>
            </select>
            <p class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AI_HELP') }}</p>
          </template>

          <template v-if="selectedStep.block_type === 'run_macro'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.MACRO') }}</label>
            <select v-model="selectedStep.config.macro_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
              <option v-for="macro in macros" :key="macro.id" :value="macro.id">{{ macro.name }}</option>
            </select>
            <p class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.MACRO_HELP') }}</p>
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
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.MEDIA_LIBRARY') }}</label>
            <select v-model="selectedStep.config.flow_media_id" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.MEDIA_LIBRARY_NONE') }}</option>
              <option v-for="media in flowMedia.filter(item => item.kind === 'audio')" :key="media.id" :value="media.id">{{ media.name }}</option>
            </select>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.MEDIA_LIBRARY_UPLOAD') }}</label>
            <input type="file" accept="audio/*" class="w-full text-sm" @change="onLibraryFileSelected(selectedStep, $event)" />
            <p v-if="selectedStep.config.file_name" class="mt-2 text-xs text-n-slate-11">{{ selectedStep.config.file_name }}</p>
            <p v-if="uploading" class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.UPLOADING') }}</p>
          </template>

          <template v-if="selectedStep.block_type === 'set_variable'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CAPTURE_FIELD') }}</label>
            <input v-model="selectedStep.config.field" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.VARIABLE_VALUE') }}</label>
            <input v-model="selectedStep.config.value" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
          </template>

          <template v-if="selectedStep.block_type === 'send_buttons' || selectedStep.block_type === 'send_list'">
            <p class="mb-3 rounded-lg border border-n-amber-6 bg-n-amber-2 px-3 py-2 text-xs text-n-amber-11">
              {{ t('CONVERSATION_FLOW.BUILDER.INTERACTIVE_HELP') }}
              <span v-if="flow.inbox_id && inboxes.find(item => String(item.id) === String(flow.inbox_id))?.channel_type !== 'Channel::Whatsapp'" class="mt-1 block font-semibold">
                {{ t('CONVERSATION_FLOW.BUILDER.INTERACTIVE_NOT_WHATSAPP') }}
              </span>
            </p>
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.MESSAGE') }}</label>
            <textarea v-model="selectedStep.config.text" rows="3" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">
              {{ t('CONVERSATION_FLOW.BUILDER.OPTIONS') }}
              <span class="font-normal">({{ selectedStep.block_type === 'send_buttons' ? t('CONVERSATION_FLOW.BUILDER.BUTTONS_MAX') : t('CONVERSATION_FLOW.BUILDER.LIST_MAX') }})</span>
            </label>
            <div v-for="(option, optionIndex) in selectedStep.config.options" :key="optionIndex" class="mb-2 flex items-center gap-2">
              <input v-model="option.title" type="text" :maxlength="selectedStep.block_type === 'send_buttons' ? 20 : 24" class="min-w-0 flex-1 rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.OPTION_PLACEHOLDER')" />
              <button type="button" class="shrink-0 text-xs text-red-500" @click="selectedStep.config.options.splice(optionIndex, 1)">{{ t('CONVERSATION_FLOW.BUILDER.REMOVE_CASE') }}</button>
            </div>
            <button
              v-if="selectedStep.config.options.length < (selectedStep.block_type === 'send_buttons' ? 3 : 10)"
              type="button"
              class="mb-3 text-xs font-medium text-n-brand"
              @click="selectedStep.config.options.push({ title: '' })"
            >
              + {{ t('CONVERSATION_FLOW.BUILDER.ADD_OPTION') }}
            </button>
            <label class="mb-3 flex cursor-pointer items-center gap-2 text-xs text-n-slate-11">
              <input v-model="selectedStep.config.wait_reply" type="checkbox" class="h-4 w-4 accent-n-brand" />
              {{ t('CONVERSATION_FLOW.BUILDER.WAIT_FOR_CHOICE') }}
            </label>
            <template v-if="selectedStep.config.wait_reply">
              <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.CAPTURE_FIELD') }}</label>
              <input v-model="selectedStep.config.field" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
              <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_MINUTES') }}</label>
              <input v-model.number="selectedStep.config.timeout_minutes" type="number" min="0" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
              <p class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TIMEOUT_ZERO_HELP') }}</p>
            </template>
          </template>

          <template v-if="selectedStep.block_type === 'move_lead_column'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LEAD_COLUMN') }}</label>
            <select v-model="selectedStep.config.column" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
              <option value="open">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_OPEN') }}</option>
              <option value="pending">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_PENDING') }}</option>
              <option value="snoozed">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_SNOOZED') }}</option>
              <option value="resolved">{{ t('CONVERSATION_FLOW.BUILDER.STATUS_RESOLVED') }}</option>
              <option v-for="column in leadColumns" :key="column.id" :value="`custom:${column.id}`">{{ column.name }}</option>
            </select>
            <p class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LEAD_COLUMN_HELP') }}</p>
          </template>

          <template v-if="selectedStep.block_type === 'lose_deal'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.LOST_REASON') }}</label>
            <input v-model="selectedStep.config.lost_reason" type="text" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
          </template>

          <template v-if="selectedStep.block_type === 'create_deal_task'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TASK_TITLE') }}</label>
            <input v-model="selectedStep.config.title" type="text" class="mb-3 w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" :placeholder="t('CONVERSATION_FLOW.BUILDER.TASK_TITLE_PLACEHOLDER')" />
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.TASK_DUE_HOURS') }}</label>
            <input v-model.number="selectedStep.config.due_in_hours" type="number" min="1" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12" />
          </template>

          <template v-if="selectedStep.block_type === 'add_deal_participant' || selectedStep.block_type === 'assign_deal_agent'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.AGENT') }}</label>
            <select v-model="selectedStep.config.agent_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
              <option v-for="agent in agents" :key="agent.id" :value="agent.id">{{ agent.name }}</option>
            </select>
          </template>

          <template v-if="selectedStep.block_type === 'set_deal_priority'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY') }}</label>
            <select v-model="selectedStep.config.priority" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="none">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY_NONE') }}</option>
              <option value="low">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY_LOW') }}</option>
              <option value="medium">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY_MEDIUM') }}</option>
              <option value="high">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY_HIGH') }}</option>
            </select>
          </template>

          <template v-if="selectedStep.block_type === 'set_conversation_priority'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY') }}</label>
            <select v-model="selectedStep.config.priority" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="low">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY_LOW') }}</option>
              <option value="medium">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY_MEDIUM') }}</option>
              <option value="high">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY_HIGH') }}</option>
              <option value="urgent">{{ t('CONVERSATION_FLOW.BUILDER.PRIORITY_URGENT') }}</option>
            </select>
          </template>

          <template v-if="selectedStep.block_type === 'apply_sla'">
            <label class="mb-1 block text-xs font-medium text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.SLA_POLICY') }}</label>
            <select v-model="selectedStep.config.sla_policy_id" class="w-full rounded-lg border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12">
              <option value="">{{ t('CONVERSATION_FLOW.BUILDER.CHOOSE') }}</option>
              <option v-for="policy in slaPolicies" :key="policy.id" :value="policy.id">{{ policy.name }}</option>
            </select>
            <p class="mt-2 text-xs text-n-slate-11">{{ t('CONVERSATION_FLOW.BUILDER.SLA_HELP') }}</p>
          </template>

          <p v-if="['unassign_agent', 'unassign_team', 'resolve_conversation', 'reopen_conversation', 'win_deal', 'remove_lead_column'].includes(selectedStep.block_type)" class="text-xs text-n-slate-11">
            {{ t('CONVERSATION_FLOW.BUILDER.NO_CONFIG') }}
          </p>
        </div>
      </div>
    </div>
  </SettingsLayout>
</template>
