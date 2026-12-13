<script setup>
import { ref, computed, watch, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useRoute } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import DealsAPI from 'dashboard/api/deals';
import KanbanBoard from '../components/KanbanBoard.vue';
import DealList from '../components/DealList.vue';
import KanbanReports from '../components/KanbanReports.vue';
import DealModal from '../components/DealModal.vue';
import DealDrawer from '../components/DealDrawer.vue';
import DealImportModal from '../components/DealImportModal.vue';
import PipelineModal from '../components/PipelineModal.vue';
import PipelineSettingsModal from '../components/PipelineSettingsModal.vue';
import PipelineAutomationModal from '../components/PipelineAutomationModal.vue';
import ProductManagerModal from '../components/ProductManagerModal.vue';
import LostReasonManagerModal from '../components/LostReasonManagerModal.vue';
import StageAutomationModal from '../components/StageAutomationModal.vue';
import StageBulkMessageModal from '../components/StageBulkMessageModal.vue';

const { t } = useI18n();
const store = useStore();
const route = useRoute();
const { accountId } = useAccount();
const currentUser = useMapGetter('getCurrentUser');

const isAdministrator = computed(
  () =>
    currentUser.value?.accounts?.find(
      account => account.id === accountId.value
    )?.role === 'administrator'
);

const pipelines = computed(() => store.getters['kanban/getPipelines']);
const uiFlags = computed(() => store.getters['kanban/getUIFlags']);
const selectedPipelineId = ref(null);
const selectedPipeline = computed(() =>
  selectedPipelineId.value
    ? store.getters['kanban/getPipelineById'](selectedPipelineId.value)
    : null
);
const cardDisplay = computed(() => selectedPipeline.value?.card_display || {});
const customFieldDefinitions = computed(() =>
  selectedPipelineId.value
    ? store.getters['kanban/getCustomFieldDefinitions'](
        selectedPipelineId.value
      )
    : []
);
const stages = computed(() =>
  selectedPipelineId.value
    ? store.getters['kanban/getStages'](selectedPipelineId.value)
    : []
);
const dealsByStage = stageId =>
  store.getters['kanban/getDealsByStage'](stageId);

// Totais do cabeçalho da coluna calculados dos negócios já carregados:
// a resposta de cada ação já atualiza o negócio na tela, então não
// precisa recarregar funis/quadro só para refrescar número.
const stageTotals = computed(() => {
  const totals = {};
  stages.value.forEach(stage => {
    const deals = dealsByStage(stage.id);
    totals[stage.id] = {
      total: deals.length,
      amountInCents: deals.reduce(
        (sum, deal) => sum + (deal.amount_in_cents || 0),
        0
      ),
    };
  });
  return totals;
});

// Remontar o quadro ressincroniza os cards com a store depois de um
// erro de arraste, sem pedir o quadro inteiro ao servidor.
const boardKey = ref(0);
const resyncBoard = () => {
  boardKey.value += 1;
};

// Visão em lista: todos os negócios do funil, na ordem das etapas, com
// filtro de status feito na tela (o quadro já carrega o funil inteiro).
const view = ref('kanban');
const statusFilter = ref('');
const periodFilter = ref('');
// Filtros de origem e tipo (PF/PJ): valem para o quadro e para a lista.
const sourceFilter = ref('');
const contactTypeFilter = ref('');
const allDeals = computed(() =>
  stages.value.flatMap(stage => dealsByStage(stage.id))
);

// Filtro por campo: a usuária escolhe o campo (valor, status, prioridade,
// responsável, contato, data de criação ou um campo personalizado) e o
// valor; o quadro e a lista mostram só os negócios que batem. Tudo é
// filtrado na tela, sem nova busca no servidor.
const agents = useMapGetter('agents/getAgents');
const filterField = ref('');
const filterValue = ref('');

const filterFields = computed(() => {
  const builtIn = [
    { key: 'amount', label: t('KANBAN.AMOUNT'), type: 'currency' },
    {
      key: 'status',
      label: t('KANBAN.STATUS'),
      type: 'select',
      options: [
        { value: 'open', label: t('KANBAN.STATUS_OPEN') },
        { value: 'won', label: t('KANBAN.STATUS_WON') },
        { value: 'lost', label: t('KANBAN.STATUS_LOST') },
      ],
    },
    {
      key: 'priority',
      label: t('KANBAN.PRIORITY'),
      type: 'select',
      options: [
        { value: 'none', label: t('KANBAN.PRIORITY_NONE') },
        { value: 'low', label: t('KANBAN.PRIORITY_LOW') },
        { value: 'medium', label: t('KANBAN.PRIORITY_MEDIUM') },
        { value: 'high', label: t('KANBAN.PRIORITY_HIGH') },
      ],
    },
    {
      key: 'assignee',
      label: t('KANBAN.ASSIGNEE'),
      type: 'select',
      options: [
        { value: 'none', label: t('KANBAN.ASSIGNEE_NONE') },
        ...(agents.value || []).map(agent => ({
          value: String(agent.id),
          label: agent.name,
        })),
      ],
    },
    { key: 'contact', label: t('KANBAN.CONTACT'), type: 'text' },
    { key: 'created_at', label: t('KANBAN.CREATED_AT'), type: 'date' },
  ];
  const custom = customFieldDefinitions.value.map(definition => ({
    key: `custom:${definition.id}`,
    label: definition.name,
    type: definition.field_type,
    options: (definition.options || []).map(option => ({
      value: option,
      label: option,
    })),
  }));
  return [...builtIn, ...custom];
});

const selectedFilterField = computed(
  () => filterFields.value.find(field => field.key === filterField.value) || null
);

// Aceita "171,86", "1.234,56" e "29.90" (mesma regra da importação de CSV).
const parseBRL = value => {
  if (value === null || value === undefined || value === '') return null;
  if (typeof value === 'number') return value;
  const text = String(value).replace(/[^\d.,-]/g, '').trim();
  if (!text) return null;
  const normalized = text.includes(',')
    ? text.replace(/\./g, '').replace(',', '.')
    : text;
  const parsed = Number.parseFloat(normalized);
  return Number.isNaN(parsed) ? null : parsed;
};

const localDateString = value => {
  if (!value) return '';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return String(value).slice(0, 10);
  return date.toLocaleDateString('en-CA');
};

// Filtro por período (Hoje, Esta semana, Este mês, Este trimestre ou todo
// o período). A data usada é a do ganho (won_at), da perda (lost_at) ou da
// criação (created_at) para negócios abertos — assim "ganhos esta semana"
// mostra o que foi ganho nesta semana, não o que foi criado nela.
const periodStart = period => {
  const now = new Date();
  if (period === 'today') {
    return new Date(now.getFullYear(), now.getMonth(), now.getDate());
  }
  if (period === 'week') {
    const start = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const daysSinceMonday = (start.getDay() + 6) % 7;
    start.setDate(start.getDate() - daysSinceMonday);
    return start;
  }
  if (period === 'month') {
    return new Date(now.getFullYear(), now.getMonth(), 1);
  }
  if (period === 'quarter') {
    return new Date(now.getFullYear(), Math.floor(now.getMonth() / 3) * 3, 1);
  }
  return null;
};

const matchesPeriod = deal => {
  if (!periodFilter.value) return true;
  const start = periodStart(periodFilter.value);
  if (!start) return true;
  const refDate =
    deal.status === 'won'
      ? deal.won_at
      : deal.status === 'lost'
        ? deal.lost_at
        : deal.created_at;
  if (!refDate) return false;
  return new Date(refDate) >= start;
};

const matchesFilter = deal => {
  if (!filterField.value || !filterValue.value) return true;
  const field = selectedFilterField.value;
  if (!field) return true;
  const query = filterValue.value.trim();
  if (field.key === 'amount') {
    const wanted = parseBRL(query);
    return wanted !== null && Math.round(wanted * 100) === (deal.amount_in_cents || 0);
  }
  if (field.key === 'status') return deal.status === query;
  if (field.key === 'priority') return deal.priority_level === query;
  if (field.key === 'assignee') {
    // Responsável principal ou participante: filtrar por uma pessoa
    // mostra também os negócios em que ela só participa.
    if (query === 'none')
      return !deal.assignee_id && !(deal.participant_ids || []).length;
    return (
      String(deal.assignee_id) === query ||
      (deal.participant_ids || []).map(String).includes(query)
    );
  }
  if (field.key === 'contact') {
    // Principal ou adicional: filtrar por um nome acha o negócio mesmo
    // quando a pessoa é só contato adicional dele.
    const names = [
      deal.contact?.name || '',
      ...(deal.additional_contacts || []).map(contact => contact.name || ''),
    ];
    return names.some(name =>
      name.toLowerCase().includes(query.toLowerCase())
    );
  }
  if (field.key === 'created_at') {
    return localDateString(deal.created_at) === query;
  }
  const raw = deal.custom_attributes?.[field.key.replace('custom:', '')];
  if (raw === '' || raw === null || raw === undefined) return false;
  if (field.type === 'number' || field.type === 'currency') {
    const wanted = parseBRL(query);
    const actual = parseBRL(raw);
    return (
      wanted !== null &&
      actual !== null &&
      Math.round(wanted * 100) === Math.round(actual * 100)
    );
  }
  if (field.type === 'select') return String(raw) === query;
  if (field.type === 'date') return String(raw).slice(0, 10) === query;
  return String(raw).toLowerCase().includes(query.toLowerCase());
};

// Busca livre do topo: nome do negócio ou nome do contato, no quadro e
// na lista. É só apresentação — os filtros de baixo continuam os mesmos.
const searchQuery = ref('');

const matchesSearch = deal => {
  const query = searchQuery.value.trim().toLowerCase();
  if (!query) return true;
  return (
    (deal.name || '').toLowerCase().includes(query) ||
    (deal.contact?.name || '').toLowerCase().includes(query)
  );
};

// Quantos filtros do painel estão ligados (para o selo no botão Filtro).
const activeFilterCount = computed(
  () =>
    [
      statusFilter.value,
      periodFilter.value,
      sourceFilter.value,
      contactTypeFilter.value,
    ].filter(Boolean).length + (filterField.value && filterValue.value ? 1 : 0)
);

const clearAllFilters = () => {
  statusFilter.value = '';
  periodFilter.value = '';
  sourceFilter.value = '';
  contactTypeFilter.value = '';
  clearFilter();
};

const filteredDealsByStage = stageId =>
  dealsByStage(stageId).filter(
    deal =>
      matchesSearch(deal) &&
      matchesFilter(deal) &&
      matchesPeriod(deal) &&
      (!statusFilter.value || deal.status === statusFilter.value) &&
      (!sourceFilter.value || deal.source === sourceFilter.value) &&
      (!contactTypeFilter.value ||
        deal.contact_type === contactTypeFilter.value)
  );

const filteredCount = computed(() => {
  if (!filterField.value || !filterValue.value) return null;
  return allDeals.value.filter(matchesFilter).length;
});

const clearFilter = () => {
  filterField.value = '';
  filterValue.value = '';
};

watch(filterField, () => {
  filterValue.value = '';
});

watch(selectedPipelineId, () => {
  clearFilter();
  searchQuery.value = '';
  statusFilter.value = '';
  periodFilter.value = '';
  sourceFilter.value = '';
  contactTypeFilter.value = '';
});

const listDeals = computed(() => {
  let all = allDeals.value;
  if (statusFilter.value) {
    all = all.filter(deal => deal.status === statusFilter.value);
  }
  if (sourceFilter.value) {
    all = all.filter(deal => deal.source === sourceFilter.value);
  }
  if (contactTypeFilter.value) {
    all = all.filter(deal => deal.contact_type === contactTypeFilter.value);
  }
  return all.filter(
    deal => matchesSearch(deal) && matchesFilter(deal) && matchesPeriod(deal)
  );
});

const viewButtonClass = target =>
  view.value === target
    ? 'flex h-10 w-10 items-center justify-center bg-woot-500 text-sm font-medium leading-none text-white'
    : 'flex h-10 w-10 items-center justify-center bg-white text-sm font-medium leading-none text-slate-700 hover:bg-slate-50 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700';

const showDealModal = ref(false);
const showDealDrawer = ref(false);
const showImportModal = ref(false);
const showProductManagerModal = ref(false);
const showLostReasonManagerModal = ref(false);
const drawerDealId = ref(null);
const drawerInitialSection = ref(null);
const showPipelineModal = ref(false);
const showSettingsModal = ref(false);
const settingsInitialSection = ref('general');
const showStageAutomationModal = ref(false);
const automationStage = ref(null);
const showStageBulkMessageModal = ref(false);
const bulkMessageStage = ref(null);
const prefilledContactId = ref(null);
const prefilledConversationId = ref(null);
const confirmDialogRef = ref(null);
const confirmAction = ref(null);
const confirmTitle = ref('');
const confirmDescription = ref('');

const loadBoard = async pipelineId => {
  if (!pipelineId) return;
  await store.dispatch('kanban/getBoard', pipelineId);
};

// Link da busca global (?pipeline_id=&deal_id=&section=tasks): abre a
// gaveta do negócio, na seção de tarefas quando pedido. Se o negócio
// não veio no quadro (ex.: filtro), busca só ele.
const openDealFromQuery = async () => {
  const dealId = Number(route.query.deal_id);
  if (!dealId) return;
  if (!store.getters['kanban/getDealById'](dealId)?.id) {
    await store.dispatch('kanban/refreshDeal', dealId);
  }
  if (!store.getters['kanban/getDealById'](dealId)?.id) return;
  drawerDealId.value = dealId;
  drawerInitialSection.value =
    route.query.section === 'tasks' ? 'tasks' : null;
  showDealDrawer.value = true;
};

// Trocar de funil pelo menu lateral (quando já está no quadro).
watch(
  () => route.query.pipeline_id,
  async pipelineId => {
    const id = Number(pipelineId);
    if (id && id !== selectedPipelineId.value) {
      selectedPipelineId.value = id;
      await loadBoard(id);
    }
    await openDealFromQuery();
  }
);

watch(
  () => route.query.deal_id,
  async () => {
    // Funil diferente: quem abre é o watcher do pipeline, depois de
    // carregar o quadro certo.
    const pipelineId = Number(route.query.pipeline_id);
    if (pipelineId && pipelineId !== selectedPipelineId.value) return;
    await openDealFromQuery();
  }
);

const init = async () => {
  if (!agents.value?.length) store.dispatch('agents/get');
  store.dispatch('kanban/getProducts').catch(() => {});
  const loaded = await store.dispatch('kanban/getPipelines');
  const firstPipeline = loaded[0];
  if (!firstPipeline) return;
  const pipelineId = Number(route.query.pipeline_id) || firstPipeline.id;
  selectedPipelineId.value = pipelineId;
  await loadBoard(pipelineId);
  await openDealFromQuery();
  if (route.query.conversation_id || route.query.contact_id) {
    prefilledConversationId.value = route.query.conversation_id || null;
    prefilledContactId.value = route.query.contact_id || null;
    showDealModal.value = true;
  }
};

onMounted(init);

const openNewDeal = () => {
  prefilledContactId.value = null;
  prefilledConversationId.value = null;
  showDealModal.value = true;
};

const openPipelineSettings = section => {
  settingsInitialSection.value = section;
  showSettingsModal.value = true;
};

// Funil de repescagem: cria o funil com as etapas prontas e sugere a
// regra que leva os parados para lá (no funil atual). Fechar o modal da
// regra sem salvar só dispensa a sugestão — o funil já existe.
const showRecaptureAutomationModal = ref(false);
const recaptureAutomationPreset = ref(null);
const isCreatingRecapture = ref(false);

const onCreateRecapture = async () => {
  if (!selectedPipeline.value) return;
  isCreatingRecapture.value = true;
  try {
    const recapture = await store.dispatch(
      'kanban/createRecapturePipeline'
    );
    useAlert(t('KANBAN.RECAPTURE_CREATE_SUCCESS'));
    const firstStage = (recapture.stages || [])
      .slice()
      .sort((a, b) => a.position - b.position)[0];
    recaptureAutomationPreset.value = {
      name: t('KANBAN.RECAPTURE_RULE_NAME'),
      enabled: true,
      trigger: 'deal_stalled',
      trigger_config: { days: 7 },
      conditions: [],
      actions: firstStage
        ? [{ type: 'move_to_stage', stage_id: firstStage.id }]
        : [],
    };
    showRecaptureAutomationModal.value = true;
  } catch (error) {
    useAlert(error.message || t('KANBAN.API.ERROR'));
  } finally {
    isCreatingRecapture.value = false;
  }
};

// Clicar no card abre a gaveta lateral; o modal só cria negócio novo.
const openDeal = deal => {
  drawerDealId.value = deal.id;
  drawerInitialSection.value = null;
  showDealDrawer.value = true;
};

// Clicar no relógio da tarefa abre a gaveta já na seção de tarefas.
const openDealAtTasks = deal => {
  drawerDealId.value = deal.id;
  drawerInitialSection.value = 'tasks';
  showDealDrawer.value = true;
};

// Salvar já atualiza o negócio na tela pela resposta da ação; fechar
// o modal/gaveta não recarrega nada.
const onDealSaved = () => {
  showDealModal.value = false;
};

const onDrawerSaved = () => {};

const onDrawerClose = () => {
  showDealDrawer.value = false;
  drawerDealId.value = null;
  drawerInitialSection.value = null;
};

const onPipelineSaved = pipeline => {
  showPipelineModal.value = false;
  // Funil novo nasce vazio: seleciona ele e limpa os negócios na tela,
  // sem buscar nada. (Antes o quadro do funil antigo esvaziava sem
  // trocar a seleção.)
  selectedPipelineId.value = pipeline.id;
  store.commit('SET_KANBAN_DEALS', []);
};

const onPipelineDeleted = async () => {
  showSettingsModal.value = false;
  const firstPipeline = pipelines.value[0];
  selectedPipelineId.value = firstPipeline ? firstPipeline.id : null;
  // Negócios do funil que sobrou não estão na tela: busca só o quadro.
  await loadBoard(selectedPipelineId.value);
};

const onMoveDeal = async ({ id, stageId, position }) => {
  try {
    await store.dispatch('kanban/moveDeal', { id, stageId, position });
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
    resyncBoard();
  }
};

const onMarkAsWon = async dealId => {
  try {
    await store.dispatch('kanban/markDealAsWon', dealId);
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
    resyncBoard();
  }
};

const askConfirm = ({ title, description, action }) => {
  confirmTitle.value = title;
  confirmDescription.value = description;
  confirmAction.value = action;
  confirmDialogRef.value?.open?.();
};

const onConfirmDialog = async () => {
  const action = confirmAction.value;
  confirmAction.value = null;
  if (!action) return;
  try {
    await action();
    confirmDialogRef.value?.close?.();
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
    resyncBoard();
  }
};

const onRequestLost = dealId => {
  const deal = store.getters['kanban/getDealById'](dealId);
  if (deal?.id) openDeal(deal);
};

const onRequestDelete = dealId => {
  askConfirm({
    title: t('KANBAN.DELETE_DEAL'),
    description: t('KANBAN.DELETE_DEAL_CONFIRM'),
    action: () => store.dispatch('kanban/deleteDeal', dealId),
  });
};

const onRenameStage = async ({ id, name }) => {
  try {
    await store.dispatch('kanban/updateStage', { id, name });
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const onDeleteStage = stage => {
  askConfirm({
    title: stage.name,
    description: t('KANBAN.DELETE_STAGE_CONFIRM'),
    action: () => store.dispatch('kanban/deleteStage', stage.id),
  });
};

// Flag verde no cabeçalho da coluna: liga/desliga a mensagem ao mover na
// hora, sem abrir modal.
const onToggleStageAutomation = async stage => {
  try {
    await store.dispatch('kanban/updateStage', {
      id: stage.id,
      stage_automation_attributes: {
        move_enabled: !stage.stage_automation?.move_enabled,
      },
    });
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const openStageAutomation = stage => {
  automationStage.value = stage;
  showStageAutomationModal.value = true;
};

const onStageAutomationSaved = () => {
  showStageAutomationModal.value = false;
  automationStage.value = null;
};

const openStageBulkMessage = stage => {
  bulkMessageStage.value = stage;
  showStageBulkMessageModal.value = true;
};

const onStageBulkMessageSent = () => {
  showStageBulkMessageModal.value = false;
  bulkMessageStage.value = null;
};

// Exporta pelo backend para trazer todos os negócios do funil, não só os
// carregados na tela. O nome do arquivo vem do servidor.
const downloadBlob = (blob, filename) => {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = filename;
  link.click();
  URL.revokeObjectURL(url);
};

const onExport = async () => {
  try {
    const response = await DealsAPI.exportCsv(
      selectedPipelineId.value,
      statusFilter.value || undefined
    );
    const disposition = response.headers?.['content-disposition'] || '';
    const match = disposition.match(/filename="?([^";]+)"?/);
    downloadBlob(response.data, match?.[1] || 'negocios.csv');
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const onDealsImported = async importedPipelineId => {
  // Entraram negócios novos desconhecidos: recarrega só o quadro, e
  // só se a importação foi para o funil que está na tela.
  if (Number(importedPipelineId) === selectedPipelineId.value) {
    await loadBoard(selectedPipelineId.value);
  }
};
</script>

<template>
  <div class="flex h-full flex-col gap-3 overflow-hidden p-4">
    <!-- Barra única e compacta, estilo Krayin/Concord: funil, visão,
      busca, um botão Filtro e Novo negócio. Todo o resto foi para dentro
      do painel do Filtro ou do menu "..." — nada foi removido. -->
    <div class="flex shrink-0 flex-wrap items-center gap-2 sm:flex-nowrap sm:overflow-x-auto">
      <select
        v-if="pipelines.length > 0"
        v-model="selectedPipelineId"
        class="h-10 w-36 shrink-0 sm:w-44 rounded-lg border border-slate-300 bg-white px-3 text-sm leading-none dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
        @change="loadBoard(selectedPipelineId)"
      >
        <option
          v-for="pipeline in pipelines"
          :key="pipeline.id"
          :value="pipeline.id"
        >
          {{ pipeline.name }}
        </option>
      </select>
      <div
        v-if="selectedPipelineId"
        class="flex h-10 shrink-0 items-stretch overflow-hidden rounded-lg border border-slate-300 dark:border-slate-600"
      >
        <button
          type="button"
          :class="viewButtonClass('kanban')"
          :title="t('KANBAN.TITLE')"
          @click="view = 'kanban'"
        >
          <span class="i-lucide-kanban-square text-base" />
        </button>
        <button
          type="button"
          :class="viewButtonClass('list')"
          :title="t('KANBAN.VIEW_LIST')"
          @click="view = 'list'"
        >
          <span class="i-lucide-list text-base" />
        </button>
        <button
          type="button"
          :class="viewButtonClass('reports')"
          :title="t('KANBAN.VIEW_REPORTS')"
          @click="view = 'reports'"
        >
          <span class="i-lucide-chart-spline text-base" />
        </button>
      </div>
      <div
        v-if="view !== 'reports' && selectedPipelineId"
        class="relative order-last h-10 min-w-40 flex-1 basis-full sm:order-none sm:max-w-xs sm:basis-auto"
      >
        <span
          class="i-lucide-search pointer-events-none absolute left-3 top-1/2 z-10 size-4 -translate-y-1/2 text-slate-400"
        />
        <input
          v-model="searchQuery"
          type="search"
          :placeholder="t('KANBAN.SEARCH_DEALS')"
          class="h-10 w-full rounded-lg border border-slate-300 bg-white pl-10 pr-3 text-sm leading-none dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
        />
      </div>
      <Popover v-if="view !== 'reports' && selectedPipelineId">
        <template #default>
          <button
            type="button"
            :title="t('KANBAN.FILTER')"
            class="relative flex h-10 shrink-0 items-center justify-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3 text-sm font-medium leading-none text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700"
          >
            <span class="i-lucide-list-filter text-base" />
            <span
              v-if="activeFilterCount > 0"
              class="flex size-5 items-center justify-center rounded-full bg-woot-500 text-xs font-semibold text-white"
            >
              {{ activeFilterCount }}
            </span>
          </button>
        </template>
        <template #content="{ hide }">
          <div class="flex w-80 max-w-[calc(100vw-2rem)] flex-col gap-3 p-4">
            <p class="text-sm font-semibold text-slate-900 dark:text-white">
              {{ t('KANBAN.FILTER') }}
            </p>
            <label class="flex flex-col gap-1">
              <span class="text-xs font-medium text-slate-500 dark:text-slate-400">
                {{ t('KANBAN.STATUS') }}
              </span>
              <select
                v-model="statusFilter"
                class="w-full rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option value="">{{ t('KANBAN.STATUS_ALL') }}</option>
                <option value="open">{{ t('KANBAN.STATUS_OPEN') }}</option>
                <option value="won">{{ t('KANBAN.STATUS_WON') }}</option>
                <option value="lost">{{ t('KANBAN.STATUS_LOST') }}</option>
              </select>
            </label>
            <label class="flex flex-col gap-1">
              <span class="text-xs font-medium text-slate-500 dark:text-slate-400">
                {{ t('KANBAN.PERIOD') }}
              </span>
              <select
                v-model="periodFilter"
                class="w-full rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option value="">{{ t('KANBAN.PERIOD_ALL') }}</option>
                <option value="today">{{ t('KANBAN.PERIOD_TODAY') }}</option>
                <option value="week">{{ t('KANBAN.PERIOD_WEEK') }}</option>
                <option value="month">{{ t('KANBAN.PERIOD_MONTH') }}</option>
                <option value="quarter">{{ t('KANBAN.PERIOD_QUARTER') }}</option>
              </select>
            </label>
            <label class="flex flex-col gap-1">
              <span class="text-xs font-medium text-slate-500 dark:text-slate-400">
                {{ t('KANBAN.DEAL_SOURCE') }}
              </span>
              <select
                v-model="sourceFilter"
                class="w-full rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option value="">{{ t('KANBAN.DEAL_SOURCE_ALL') }}</option>
                <option value="inbound">{{ t('KANBAN.DEAL_SOURCE_INBOUND') }}</option>
                <option value="outbound">{{ t('KANBAN.DEAL_SOURCE_OUTBOUND') }}</option>
                <option value="other">{{ t('KANBAN.DEAL_SOURCE_OTHER') }}</option>
              </select>
            </label>
            <label class="flex flex-col gap-1">
              <span class="text-xs font-medium text-slate-500 dark:text-slate-400">
                {{ t('KANBAN.CONTACT_TYPE') }}
              </span>
              <select
                v-model="contactTypeFilter"
                class="w-full rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option value="">{{ t('KANBAN.CONTACT_TYPE_ALL') }}</option>
                <option value="individual">{{ t('KANBAN.CONTACT_TYPE_INDIVIDUAL') }}</option>
                <option value="company">{{ t('KANBAN.CONTACT_TYPE_COMPANY') }}</option>
              </select>
            </label>
            <div class="h-px bg-slate-200 dark:bg-slate-700" />
            <label class="flex flex-col gap-1">
              <span class="text-xs font-medium text-slate-500 dark:text-slate-400">
                {{ t('KANBAN.FILTER_BY') }}
              </span>
              <select
                v-model="filterField"
                class="w-full rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option value="">{{ t('KANBAN.FILTER_CHOOSE_FIELD') }}</option>
                <option
                  v-for="field in filterFields"
                  :key="field.key"
                  :value="field.key"
                >
                  {{ field.label }}
                </option>
              </select>
            </label>
            <select
              v-if="selectedFilterField?.type === 'select'"
              v-model="filterValue"
              class="w-full rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            >
              <option value="">{{ t('KANBAN.FILTER_CHOOSE_VALUE') }}</option>
              <option
                v-for="option in selectedFilterField.options"
                :key="option.value"
                :value="option.value"
              >
                {{ option.label }}
              </option>
            </select>
            <input
              v-else-if="selectedFilterField?.type === 'date'"
              v-model="filterValue"
              type="date"
              class="w-full rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            />
            <input
              v-else-if="selectedFilterField"
              v-model="filterValue"
              type="text"
              :placeholder="t('KANBAN.FILTER_VALUE_PLACEHOLDER')"
              class="w-full rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            />
            <div class="flex items-center justify-between gap-2">
              <button
                type="button"
                class="rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700"
                @click="clearAllFilters"
              >
                {{ t('KANBAN.FILTER_CLEAR_ALL') }}
              </button>
              <span
                v-if="filteredCount !== null"
                class="text-sm text-slate-500 dark:text-slate-400"
              >
                {{ t('KANBAN.FILTER_COUNT', { count: filteredCount }) }}
              </span>
              <button
                type="button"
                class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600"
                @click="hide"
              >
                {{ t('KANBAN.DONE') }}
              </button>
            </div>
          </div>
        </template>
      </Popover>
      <Popover>
        <template #default>
          <button
            type="button"
            :title="t('KANBAN.MORE_ACTIONS')"
            class="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg border border-slate-300 bg-white text-sm font-medium leading-none text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700"
          >
            <span class="i-lucide-ellipsis text-base" />
          </button>
        </template>
        <template #content="{ hide }">
          <div class="flex w-64 max-w-[calc(100vw-2rem)] flex-col gap-0.5 p-2">
            <button
              v-if="selectedPipelineId"
              type="button"
              class="w-full rounded-lg px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="hide(); onExport()"
            >
              {{ t('KANBAN.EXPORT_CSV') }}
            </button>
            <button
              v-if="selectedPipelineId"
              type="button"
              class="w-full rounded-lg px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="hide(); showImportModal = true"
            >
              {{ t('KANBAN.IMPORT_CSV') }}
            </button>
            <button
              v-if="isAdministrator && selectedPipelineId"
              type="button"
              class="w-full rounded-lg px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="hide(); openPipelineSettings('custom-fields')"
            >
              {{ t('KANBAN.CUSTOM_FIELDS') }}
            </button>
            <button
              v-if="isAdministrator && selectedPipelineId"
              type="button"
              class="w-full rounded-lg px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="hide(); openPipelineSettings('automations')"
            >
              {{ t('KANBAN.AUTOMATION_RULES') }}
            </button>
            <button
              v-if="isAdministrator"
              type="button"
              class="w-full rounded-lg px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="hide(); showProductManagerModal = true"
            >
              {{ t('KANBAN.PRODUCTS') }}
            </button>
            <button
              v-if="isAdministrator"
              type="button"
              class="w-full rounded-lg px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="hide(); showLostReasonManagerModal = true"
            >
              {{ t('KANBAN.LOST_REASONS') }}
            </button>
            <button
              v-if="isAdministrator && selectedPipelineId"
              type="button"
              class="w-full rounded-lg px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="hide(); openPipelineSettings('general')"
            >
              {{ t('KANBAN.PIPELINE_SETTINGS') }}
            </button>
            <button
              v-if="isAdministrator && selectedPipelineId"
              type="button"
              :disabled="isCreatingRecapture"
              class="w-full rounded-lg px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="hide(); onCreateRecapture()"
            >
              {{ t('KANBAN.RECAPTURE_CREATE') }}
            </button>
            <button
              type="button"
              class="w-full rounded-lg px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="hide(); showPipelineModal = true"
            >
              {{ t('KANBAN.NEW_PIPELINE') }}
            </button>
          </div>
        </template>
      </Popover>
      <button
        type="button"
        :disabled="!selectedPipelineId"
        class="ml-auto flex h-10 shrink-0 items-center justify-center rounded-lg bg-woot-500 px-4 text-sm font-medium leading-none text-white hover:bg-woot-600 disabled:opacity-50"
        @click="openNewDeal"
      >
        {{ t('KANBAN.NEW_DEAL') }}
      </button>
    </div>
    <!-- Spinner de tela cheia só na primeira carga; depois o quadro
      continua visível enquanto os dados trocam (sem piscada). -->
    <div
      v-if="
        (uiFlags.isFetching || uiFlags.isFetchingBoard) &&
        pipelines.length === 0
      "
      class="flex flex-1 items-center justify-center"
    >
      <Spinner />
    </div>
    <div
      v-else-if="pipelines.length === 0"
      class="flex flex-1 flex-col items-center justify-center gap-3 text-center"
    >
      <p class="text-sm text-slate-500 dark:text-slate-400">{{ t('KANBAN.NO_PIPELINES') }}</p>
      <button
        type="button"
        class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600"
        @click="showPipelineModal = true"
      >
        {{ t('KANBAN.NEW_PIPELINE') }}
      </button>
    </div>
    <div
      v-else-if="stages.length === 0"
      class="flex flex-1 items-center justify-center"
    >
      <p class="text-sm text-slate-500 dark:text-slate-400">{{ t('KANBAN.EMPTY_PIPELINE') }}</p>
    </div>
    <DealList
      v-else-if="view === 'list'"
      :deals="listDeals"
      :stages="stages"
      @select-deal="openDeal"
    />
    <KanbanReports
      v-else-if="view === 'reports'"
      :deals="allDeals"
      :stages="stages"
      :pipeline-id="selectedPipelineId"
    />
    <KanbanBoard
      v-else
      :key="boardKey"
      :stages="stages"
      :stage-totals="stageTotals"
      :deals-by-stage="filteredDealsByStage"
      :card-display="cardDisplay"
      :custom-field-definitions="customFieldDefinitions"
      @move-deal="onMoveDeal"
      @select-deal="openDeal"
      @open-tasks="openDealAtTasks"
      @mark-as-won="onMarkAsWon"
      @request-lost="onRequestLost"
      @request-delete="onRequestDelete"
      @rename-stage="onRenameStage"
      @delete-stage="onDeleteStage"
      @open-stage-automation="openStageAutomation"
      @toggle-stage-automation="onToggleStageAutomation"
      @open-stage-bulk-message="openStageBulkMessage"
    />
    <Dialog
      ref="confirmDialogRef"
      type="alert"
      :title="confirmTitle"
      :description="confirmDescription"
      :confirm-button-label="t('KANBAN.DELETE')"
      @confirm="onConfirmDialog"
    />
    <DealImportModal
      v-if="showImportModal"
      :pipelines="pipelines"
      :pipeline-id="selectedPipelineId"
      @close="showImportModal = false"
      @imported="onDealsImported"
    />
    <DealModal
      v-if="showDealModal"
      :stages="stages"
      :pipeline-id="selectedPipelineId"
      :pipeline-source="selectedPipeline?.source"
      :custom-field-definitions="customFieldDefinitions"
      :prefilled-contact-id="prefilledContactId"
      :prefilled-conversation-id="prefilledConversationId"
      @close="showDealModal = false"
      @saved="onDealSaved"
    />
    <DealDrawer
      v-if="showDealDrawer && drawerDealId"
      :deal-id="drawerDealId"
      :stages="stages"
      :pipeline-id="selectedPipelineId"
      :custom-field-definitions="customFieldDefinitions"
      :initial-section="drawerInitialSection"
      @close="onDrawerClose"
      @saved="onDrawerSaved"
    />
    <PipelineModal
      v-if="showPipelineModal"
      @close="showPipelineModal = false"
      @saved="onPipelineSaved"
    />
    <PipelineSettingsModal
      v-if="showSettingsModal && selectedPipeline"
      :pipeline="selectedPipeline"
      :stages="stages"
      :agents="agents"
      :initial-section="settingsInitialSection"
      @close="showSettingsModal = false"
      @deleted="onPipelineDeleted"
    />
    <PipelineAutomationModal
      v-if="showRecaptureAutomationModal && selectedPipeline"
      :pipeline="selectedPipeline"
      :stages="stages"
      :custom-field-definitions="customFieldDefinitions"
      :agents="agents"
      :preset="recaptureAutomationPreset"
      @close="showRecaptureAutomationModal = false"
      @saved="showRecaptureAutomationModal = false"
    />
    <ProductManagerModal
      v-if="showProductManagerModal"
      @close="showProductManagerModal = false"
    />
    <LostReasonManagerModal
      v-if="showLostReasonManagerModal"
      @close="showLostReasonManagerModal = false"
    />
    <StageAutomationModal
      v-if="showStageAutomationModal && automationStage"
      :stage="automationStage"
      :custom-field-definitions="customFieldDefinitions"
      @close="showStageAutomationModal = false"
      @saved="onStageAutomationSaved"
    />
    <StageBulkMessageModal
      v-if="showStageBulkMessageModal && bulkMessageStage"
      :stage="bulkMessageStage"
      :custom-field-definitions="customFieldDefinitions"
      @close="showStageBulkMessageModal = false"
      @sent="onStageBulkMessageSent"
    />
  </div>
</template>
