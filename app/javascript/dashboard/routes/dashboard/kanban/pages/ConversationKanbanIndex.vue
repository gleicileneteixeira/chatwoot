<script setup>
import { ref, computed, onMounted, onUnmounted, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useBulkActions } from 'dashboard/composables/chatlist/useBulkActions';
import { useConversationRequiredAttributes } from 'dashboard/composables/useConversationRequiredAttributes';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import Draggable from 'vuedraggable';
import { vOnClickOutside } from '@vueuse/components';
import ConversationApi from 'dashboard/api/inbox/conversation';
import LeadColumnsApi from 'dashboard/api/leadColumns';
import wootConstants from 'dashboard/constants/globals';
import { findSnoozeTime } from 'dashboard/helper/snoozeHelpers';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';
import { conversationUrl, frontendURL } from 'dashboard/helper/URLHelper';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import GlobalSearchButton from 'dashboard/components-next/search/GlobalSearchButton.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import StaleAlertsSettings from '../components/StaleAlertsSettings.vue';
import ConversationKanbanCard from '../components/ConversationKanbanCard.vue';
import ConversationQuickView from '../components/ConversationQuickView.vue';
import BulkLabelActions from 'dashboard/components/widgets/conversation/conversationBulkActions/BulkLabelActions.vue';
import BulkUpdateActions from 'dashboard/components/widgets/conversation/conversationBulkActions/BulkUpdateActions.vue';
import BulkAgentActions from 'dashboard/components/widgets/conversation/conversationBulkActions/BulkAgentActions.vue';
import BulkTeamActions from 'dashboard/components/widgets/conversation/conversationBulkActions/BulkTeamActions.vue';

const { t } = useI18n();
const { checkMissingAttributes } = useConversationRequiredAttributes();
const store = useStore();
const router = useRouter();
const { accountId } = useAccount();

const STATUSES = ['open', 'pending', 'snoozed', 'resolved'];
// Filtro de atenção do quadro: quem está esperando resposta, quem
// tem mensagem não lida, quem já foi respondido, ou todas. O valor
// vai para o servidor como attention_filter; '' é todas (sem filtro).
const ATTENTION_FILTERS = [
  { value: '', labelKey: 'KANBAN.CONVERSATION_KANBAN_ALL' },
  {
    value: 'unattended',
    labelKey: 'KANBAN.CONVERSATION_KANBAN_ATTENTION_UNANSWERED',
  },
  { value: 'unread', labelKey: 'KANBAN.CONVERSATION_KANBAN_ATTENTION_UNREAD' },
  {
    value: 'replied',
    labelKey: 'KANBAN.CONVERSATION_KANBAN_ATTENTION_REPLIED',
  },
];
// Filtro de data por coluna: iconzinho no título de cada coluna,
// escolha independente e salva por coluna. Padrão: Resolvido hoje,
// Aberto/Pendente/Adiado todos. Recorte no servidor (column_period).
const COLUMN_PERIODS = [
  { value: 'today', labelKey: 'KANBAN.CONVERSATION_KANBAN_RESOLVED_TODAY' },
  {
    value: 'yesterday',
    labelKey: 'KANBAN.CONVERSATION_KANBAN_RESOLVED_YESTERDAY',
  },
  { value: 'week', labelKey: 'KANBAN.CONVERSATION_KANBAN_RESOLVED_WEEK' },
  { value: 'month', labelKey: 'KANBAN.CONVERSATION_KANBAN_RESOLVED_MONTH' },
  {
    value: 'custom',
    labelKey: 'KANBAN.CONVERSATION_KANBAN_PERIOD_CUSTOM',
  },
  { value: 'all', labelKey: 'KANBAN.CONVERSATION_KANBAN_RESOLVED_ALL' },
];
// Coluna fixa sempre pastel com letra escura legível, nos dois
// temas, igual aos blocos do fluxo: fundo claro sólido, sem
// opacidade e sem virar preto no modo escuro. Padrão: Aberto
// roxo, Pendente âmbar, Adiado azul, Resolvido verde; a
// administradora troca no menu da coluna e fica salvo na conta.
const FIXED_COLOR_STYLES = {
  violet: {
    column: 'bg-violet-50/70 dark:bg-[#0a1020]/70 border-violet-200 dark:border-white/10',
    header: 'border-violet-400 text-slate-900 dark:text-violet-200 uppercase tracking-wide',
    badge: 'bg-violet-500 text-white',
    swatch: 'bg-violet-200 border-violet-400',
    hex: '#8b5cf6',
  },
  amber: {
    column: 'bg-amber-50/70 dark:bg-[#0a1020]/70 border-amber-200 dark:border-white/10',
    header: 'border-amber-400 text-slate-900 dark:text-amber-200 uppercase tracking-wide',
    badge: 'bg-amber-700 text-white',
    swatch: 'bg-amber-200 border-amber-400',
    hex: '#f59e0b',
  },
  blue: {
    column: 'bg-blue-50/70 dark:bg-[#0a1020]/70 border-blue-200 dark:border-white/10',
    header: 'border-blue-400 text-slate-900 dark:text-blue-200 uppercase tracking-wide',
    badge: 'bg-blue-700 text-white',
    swatch: 'bg-blue-200 border-blue-400',
    hex: '#3b82f6',
  },
  green: {
    column: 'bg-green-50/70 dark:bg-[#0a1020]/70 border-green-200 dark:border-white/10',
    header: 'border-green-400 text-slate-900 dark:text-green-200 uppercase tracking-wide',
    badge: 'bg-green-600 text-white',
    swatch: 'bg-green-200 border-green-400',
    hex: '#22c55e',
  },
  rose: {
    column: 'bg-rose-50/70 dark:bg-[#0a1020]/70 border-rose-200 dark:border-white/10',
    header: 'border-rose-400 text-slate-900 dark:text-rose-200 uppercase tracking-wide',
    badge: 'bg-rose-700 text-white',
    swatch: 'bg-rose-200 border-rose-400',
    hex: '#f43f5e',
  },
  teal: {
    column: 'bg-teal-50/70 dark:bg-[#0a1020]/70 border-teal-200 dark:border-white/10',
    header: 'border-teal-400 text-slate-900 dark:text-teal-200 uppercase tracking-wide',
    badge: 'bg-teal-700 text-white',
    swatch: 'bg-teal-200 border-teal-400',
    hex: '#14b8a6',
  },
  pink: {
    column: 'bg-pink-50/70 dark:bg-[#0a1020]/70 border-pink-200 dark:border-white/10',
    header: 'border-pink-400 text-slate-900 dark:text-pink-200 uppercase tracking-wide',
    badge: 'bg-pink-700 text-white',
    swatch: 'bg-pink-200 border-pink-400',
    hex: '#ec4899',
  },
  indigo: {
    column: 'bg-indigo-50/70 dark:bg-[#0a1020]/70 border-indigo-200 dark:border-white/10',
    header: 'border-indigo-400 text-slate-900 dark:text-indigo-200 uppercase tracking-wide',
    badge: 'bg-indigo-600 text-white',
    swatch: 'bg-indigo-200 border-indigo-400',
    hex: '#6366f1',
  },
};
const DEFAULT_FIXED_COLORS = {
  open: 'violet',
  pending: 'amber',
  snoozed: 'blue',
  resolved: 'green',
};
const fixedColumnColors = ref({ ...DEFAULT_FIXED_COLORS });
const fixedStyle = status =>
  FIXED_COLOR_STYLES[fixedColumnColors.value[status]] ||
  FIXED_COLOR_STYLES[DEFAULT_FIXED_COLORS[status]];
const cardStageColor = status =>
  isCustomKey(status)
    ? columnDescriptor(status).custom?.color || ''
    : fixedStyle(status).hex || '';
const applyFixedColumnColors = colors => {
  if (!colors || typeof colors !== 'object') return;
  fixedColumnColors.value = { ...DEFAULT_FIXED_COLORS, ...colors };
};


const columns = ref({ open: [], pending: [], snoozed: [], resolved: [] });
// Colunas livres: personalizadas da conta + ordem do quadro inteiro
// (fixas e personalizadas misturadas, arrastando o cabeçalho).
const customColumns = ref([]);
const boardOrder = ref([...STATUSES]);
// Colunas fixas ocultas (escolha da conta, só administrador muda):
// somem do quadro sem excluir e sem mudar o status de ninguém.
// Card marcado numa personalizada continua aparecendo nela.
const hiddenFixedColumns = ref([]);
const currentUser = useMapGetter('getCurrentUser');
const isAdministrator = computed(
  () =>
    currentUser.value?.accounts?.find(
      account => account.id === accountId.value
    )?.role === 'administrator'
);
const customKey = id => `custom:${id}`;
const isCustomKey = key => String(key).startsWith('custom:');
const customIdOf = key => Number(String(key).split(':')[1]);
const boardKeys = computed(() => {
  const valid = [
    ...STATUSES,
    ...customColumns.value.map(column => customKey(column.id)),
  ];
  return [
    ...boardOrder.value.filter(key => valid.includes(key)),
    ...valid.filter(key => !boardOrder.value.includes(key)),
  ];
});
// O que o quadro mostra: a ordem inteira menos as fixas ocultas.
const visibleBoardKeys = computed(() =>
  boardKeys.value.filter(key => !hiddenFixedColumns.value.includes(key))
);
const columnDescriptor = key => {
  if (!isCustomKey(key)) return { key, status: key, custom: null };
  const custom = customColumns.value.find(
    column => column.id === customIdOf(key)
  );
  return { key, status: null, custom };
};
// Em que coluna o card mora: marcada numa personalizada, é ela;
// senão, a coluna do status.
const keyForConversation = conversation =>
  conversation.lead_column_id &&
  customColumns.value.some(column => column.id === conversation.lead_column_id)
    ? customKey(conversation.lead_column_id)
    : conversation.status;
const ensureColumnState = key => {
  if (!columns.value[key]) columns.value[key] = [];
  if (!pageByStatus.value[key]) pageByStatus.value[key] = 1;
  if (hasMoreByStatus.value[key] === undefined) hasMoreByStatus.value[key] = true;
  if (loadingMoreByStatus.value[key] === undefined)
    loadingMoreByStatus.value[key] = false;
  if (!columnPeriods.value[key])
    columnPeriods.value[key] = { value: 'all', start: '', end: '' };
};
const isLoading = ref(false);
// O spinner de tela cheia só aparece na primeira carga. Nas seguintes
// (filtro, caixa, Atualizar, reconexão) o quadro continua visível e os
// dados trocam quando chegam — sem a piscada preta ao recarregar.
const hasLoadedOnce = ref(false);
const inboxFilter = ref('');
const searchQuery = ref('');
const lastUpdatedAt = ref(null);
// 15 por coluna de cada vez: a tela abre rápido e o resto vem rolando
// a coluna. A API não devolve total de páginas, então "tem mais" é:
// a página veio cheia (15). Se veio com menos, acabou.
const PAGE_SIZE = 15;
const pageByStatus = ref({ open: 1, pending: 1, snoozed: 1, resolved: 1 });
const hasMoreByStatus = ref({
  open: true,
  pending: true,
  snoozed: true,
  resolved: true,
});
const loadingMoreByStatus = ref({
  open: false,
  pending: false,
  snoozed: false,
  resolved: false,
});
const showSearch = ref(false);
const searchInput = ref(null);
const showInboxMenu = ref(false);
const showStaleSettings = ref(false);
const staleDialogRef = ref(null);
const attentionFilter = ref('');
const showAttentionMenu = ref(false);
// Filtro por etiqueta da conversa (ex.: follow-up): '' é todas.
const labelFilter = ref('');
const showLabelMenu = ref(false);
const columnPeriodsStorageKey = `${LOCAL_STORAGE_KEYS.LEADS_COLUMN_PERIODS}::${accountId.value}`;
const defaultColumnPeriods = () => ({
  open: { value: 'all', start: '', end: '' },
  pending: { value: 'all', start: '', end: '' },
  snoozed: { value: 'all', start: '', end: '' },
  // Migra a escolha antiga da coluna Resolvido, se houver.
  resolved: {
    value:
      LocalStorage.get(
        `${LOCAL_STORAGE_KEYS.LEADS_RESOLVED_PERIOD}::${accountId.value}`
      ) || 'today',
    start: '',
    end: '',
  },
});
const savedColumnPeriods = LocalStorage.get(columnPeriodsStorageKey);
const columnPeriods = ref({
  ...defaultColumnPeriods(),
  ...(savedColumnPeriods && typeof savedColumnPeriods === 'object'
    ? savedColumnPeriods
    : {}),
});
const showPeriodMenuFor = ref('');
const customPeriodDraft = ref({ start: '', end: '' });
// Modo de seleção em massa do quadro.
const selectionMode = ref(false);
const quickViewConversation = ref(null);
const inboxes = useMapGetter('inboxes/getInboxes');
const accountLabels = useMapGetter('labels/getLabels');
const {
  selectedConversations,
  selectedInboxes,
  selectConversation,
  deSelectConversation,
  isConversationSelected,
  resetBulkActions,
  selectAllConversations,
  onAssignAgent,
  onAssignLabels,
  onRemoveLabels,
  onAssignTeamsForBulk,
  onUpdateConversations,
} = useBulkActions();

const isSearching = computed(() => !!searchQuery.value.trim());
const totalCount = computed(() =>
  visibleBoardKeys.value.reduce(
    (sum, key) => sum + (columns.value[key]?.length || 0),
    0
  )
);
const lastUpdatedLabel = computed(() =>
  lastUpdatedAt.value
    ? t('KANBAN.CONVERSATION_KANBAN_UPDATED_AT', {
        time: lastUpdatedAt.value.toLocaleTimeString('pt-BR'),
      })
    : ''
);

const inboxById = id => (inboxes.value || []).find(inbox => inbox.id === id);

// Topo sem "Todas e Todas": todas as caixas mostra só "Caixa";
// caixa específica mostra o nome dela no lugar da palavra.
const inboxFilterLabel = computed(() => {
  if (!inboxFilter.value) return t('KANBAN.CONVERSATION_KANBAN_INBOX');
  return (
    inboxById(Number(inboxFilter.value))?.name ||
    t('KANBAN.CONVERSATION_KANBAN_INBOX')
  );
});

const onSelectInbox = id => {
  inboxFilter.value = id;
  showInboxMenu.value = false;
  loadBoard();
};

const attentionFilterLabel = computed(() => {
  const option = ATTENTION_FILTERS.find(
    item => item.value === attentionFilter.value
  );
  return t(option?.labelKey || 'KANBAN.CONVERSATION_KANBAN_ALL');
});

const attentionFilterTitle = computed(
  () =>
    `${t('KANBAN.CONVERSATION_KANBAN_ATTENTION_FILTER')}: ${attentionFilterLabel.value}`
);

const onSelectAttention = value => {
  attentionFilter.value = value;
  showAttentionMenu.value = false;
  loadBoard();
};

const labelFilterTitle = computed(
  () =>
    `${t('KANBAN.CONVERSATION_KANBAN_LABEL_FILTER')}: ${
      labelFilter.value || t('KANBAN.CONVERSATION_KANBAN_ALL_LABELS')
    }`
);

const onSelectLabel = title => {
  labelFilter.value = title;
  showLabelMenu.value = false;
  loadBoard();
};

const periodLabel = status => {
  const period = columnPeriods.value[status];
  if (period.value === 'custom' && period.start && period.end) {
    return `${period.start.split('-').reverse().join('/')} – ${period.end
      .split('-')
      .reverse()
      .join('/')}`;
  }
  const option = COLUMN_PERIODS.find(item => item.value === period.value);
  return t(option?.labelKey || 'KANBAN.CONVERSATION_KANBAN_RESOLVED_ALL');
};

const reloadColumn = async status => {
  pageByStatus.value[status] = 1;
  hasMoreByStatus.value[status] = true;
  try {
    await loadColumn(status);
    lastUpdatedAt.value = new Date();
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_LOAD_ERROR'));
  }
};

// Trocar o período recarrega só aquela coluna, da primeira página.
const onSelectColumnPeriod = async (status, value) => {
  if (value === 'custom') {
    customPeriodDraft.value = {
      start: columnPeriods.value[status].start || '',
      end: columnPeriods.value[status].end || '',
    };
    columnPeriods.value[status] = {
      ...columnPeriods.value[status],
      value: 'custom',
    };
    return;
  }
  columnPeriods.value[status] = { value, start: '', end: '' };
  showPeriodMenuFor.value = '';
  LocalStorage.set(columnPeriodsStorageKey, columnPeriods.value);
  await reloadColumn(status);
};

const onApplyCustomPeriod = async status => {
  const { start, end } = customPeriodDraft.value;
  if (!start || !end) return;
  columnPeriods.value[status] = {
    value: 'custom',
    start: start <= end ? start : end,
    end: start <= end ? end : start,
  };
  showPeriodMenuFor.value = '';
  LocalStorage.set(columnPeriodsStorageKey, columnPeriods.value);
  await reloadColumn(status);
};

// Mesmo recorte do servidor, no fuso do navegador, para evento ao
// vivo fora do período da coluna não entrar nela. Quem é
// arrastado/movido aqui dentro entra na hora, sem este critério.
// updated_at vem como epoch em segundos.
const matchesColumnPeriod = conversation => {
  const period = columnPeriods.value[keyForConversation(conversation)];
  if (!period || period.value === 'all') return true;
  const updatedAt = Number(conversation.updated_at) * 1000;
  if (!updatedAt) return true;
  const now = new Date();
  const startOfDay = date =>
    new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
  const dayMs = 24 * 60 * 60 * 1000;
  let start;
  let end;
  switch (period.value) {
    case 'yesterday':
      start = startOfDay(now) - dayMs;
      end = startOfDay(now);
      break;
    case 'week': {
      const mondayOffset = (now.getDay() + 6) % 7;
      start = startOfDay(now) - mondayOffset * dayMs;
      end = start + 7 * dayMs;
      break;
    }
    case 'month':
      start = new Date(now.getFullYear(), now.getMonth(), 1).getTime();
      end = new Date(now.getFullYear(), now.getMonth() + 1, 1).getTime();
      break;
    case 'custom': {
      if (!period.start || !period.end) return true;
      start = new Date(`${period.start}T00:00:00`).getTime();
      end = new Date(`${period.end}T00:00:00`).getTime() + dayMs;
      break;
    }
    default:
      start = startOfDay(now);
      end = start + dayMs;
  }
  return updatedAt >= start && updatedAt < end;
};

// Mesmo critério do servidor (labels no ConversationFinder), para os
// eventos ao vivo entrarem/saírem do quadro com o filtro ativo.
const matchesLabelFilter = conversation =>
  !labelFilter.value ||
  (conversation.labels || []).includes(labelFilter.value);

// Mesmo critério do servidor (attention_filter), para os eventos ao
// vivo não colocarem no quadro um card fora do filtro. Os campos vêm
// como epoch (0 = vazio) tanto na lista quanto no websocket.
// Respondidas é o complemento exato de não respondidas: já houve
// resposta humana e não estamos devendo resposta.
const matchesAttentionFilter = conversation => {
  switch (attentionFilter.value) {
    case 'unattended':
      return !conversation.first_reply_created_at || !!conversation.waiting_since;
    case 'unread':
      return (conversation.unread_count || 0) > 0;
    case 'replied':
      return !!conversation.first_reply_created_at && !conversation.waiting_since;
    default:
      return true;
  }
};

// Prévia do card: última mensagem de verdade, nunca atividade
// ("visualizada por", "marcada como pendente/resolvida"). O payload
// da lista já traz last_non_activity_message; messages[0] pode ser
// atividade no carregamento e mensagem real nos eventos ao vivo.
const previewContent = conversation => {
  if (conversation.last_non_activity_message?.content) {
    return conversation.last_non_activity_message.content;
  }
  const last = conversation.messages?.[0];
  // message_type 2 = atividade
  return last && last.message_type !== 2 ? last.content || '' : '';
};

const matchesSearch = conversation => {
  const query = searchQuery.value.trim().toLowerCase();
  if (!query) return true;
  const name = (conversation.meta?.sender?.name || '').toLowerCase();
  const preview = previewContent(conversation).toLowerCase();
  return name.includes(query) || preview.includes(query);
};

const displayedConversations = status => {
  const list = columns.value[status] || [];
  if (!isSearching.value) return list;
  return list.filter(matchesSearch);
};

// Selecionou todas as carregadas: ações em massa com nome escrito,
// não só ícone, porque é com todo mundo e pede mais atenção.
const allDisplayedSelected = computed(
  () =>
    totalCount.value > 0 &&
    selectedConversations.value.length >= totalCount.value
);

const appliedLabelsForSelection = computed(() => {
  const applied = new Set();
  selectedConversations.value.forEach(id => {
    const conversation = boardKeys.value
      .flatMap(key => columns.value[key] || [])
      .find(
      item => item.id === id
    );
    (conversation?.labels || []).forEach(label => applied.add(label));
  });
  return Array.from(applied);
});

// Lista de conversas pela API que a lista de conversas já usa:
// GET /api/v1/accounts/:id/conversations?status=&inbox_id=&page=1&per_page=15
// (ConversationApi.get). 15 por coluna, na posição estável do card
// (lead_position): responder ou chegar mensagem não faz o card
// subir; só arrastar pelo nome muda a posição. O resto vem rolando
// a coluna (loadMore).
const loadColumn = async (status, page = 1) => {
  ensureColumnState(status);
  const { data } = await ConversationApi.get({
    // Personalizada: qualquer status, só as marcadas nela. Fixa: o
    // status dela, sem marca, para não duplicar card.
    status: isCustomKey(status) ? 'all' : status,
    leadColumnId: isCustomKey(status) ? customIdOf(status) : 'none',
    inboxId: inboxFilter.value ? Number(inboxFilter.value) : undefined,
    assigneeType: 'all',
    attentionFilter: attentionFilter.value || undefined,
    // Cada coluna manda o seu período; o servidor recorta pelo
    // updated_at no fuso do navegador.
    columnPeriod: columnPeriods.value[status].value,
    periodStart: columnPeriods.value[status].start || undefined,
    periodEnd: columnPeriods.value[status].end || undefined,
    timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    labels: labelFilter.value ? [labelFilter.value] : undefined,
    sortBy: 'lead_position',
    page,
    perPage: PAGE_SIZE,
  });
  const payload = data?.data?.payload || [];
  if (page === 1) {
    columns.value[status] = payload;
  } else {
    const seen = new Set(columns.value[status].map(item => item.id));
    columns.value[status] = [
      ...columns.value[status],
      ...payload.filter(item => !seen.has(item.id)),
    ];
  }
  pageByStatus.value[status] = page;
  hasMoreByStatus.value[status] = payload.length === PAGE_SIZE;
};

const loadCustomColumns = async () => {
  try {
    const { data } = await LeadColumnsApi.get();
    customColumns.value = data.payload || [];
    boardOrder.value = data.board_order || [...STATUSES];
    hiddenFixedColumns.value = (data.hidden_columns || []).filter(key =>
      STATUSES.includes(key)
    );
    applyFixedColumnColors(data.fixed_column_colors);
    boardKeys.value.forEach(ensureColumnState);
  } catch (error) {
    // Sem as personalizadas o quadro continua com as fixas.
    customColumns.value = [];
  }
};

const loadBoard = async () => {
  isLoading.value = true;
  await loadCustomColumns();
  boardKeys.value.forEach(key => {
    ensureColumnState(key);
    pageByStatus.value[key] = 1;
    hasMoreByStatus.value[key] = true;
  });
  // Coluna oculta não carrega: ninguém vê, não gasta o servidor.
  const loads = visibleBoardKeys.value.map(key => loadColumn(key));
  try {
    // O quadro aparece quando a primeira coluna chegar; as outras
    // continuam carregando e aparecem sozinhas, sem travar a tela.
    await Promise.race(loads.map(promise => promise.catch(() => null)));
    hasLoadedOnce.value = true;
    lastUpdatedAt.value = new Date();
  } finally {
    isLoading.value = false;
  }
  const results = await Promise.allSettled(loads);
  if (results.every(result => result.status === 'rejected')) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_LOAD_ERROR'));
  }
};

const loadMore = async status => {
  if (
    !hasMoreByStatus.value[status] ||
    loadingMoreByStatus.value[status] ||
    isLoading.value ||
    isSearching.value
  ) {
    return;
  }
  loadingMoreByStatus.value[status] = true;
  try {
    await loadColumn(status, pageByStatus.value[status] + 1);
  } catch (error) {
    // Falha silenciosa aqui: a coluna continua com o que já tem e
    // o botão Atualizar recarrega tudo.
  } finally {
    loadingMoreByStatus.value[status] = false;
  }
};

// Rola a coluna até quase o fim e carrega a próxima página de 15.
const onColumnScroll = (status, event) => {
  const el = event.target;
  if (!el) return;
  if (el.scrollTop + el.clientHeight >= el.scrollHeight - 200) {
    loadMore(status);
  }
};

const onShowSearch = async () => {
  showSearch.value = true;
  await nextTick();
  searchInput.value?.focus();
};

const onHideSearch = () => {
  showSearch.value = false;
  searchQuery.value = '';
};

const loadOpenColumn = async () => {
  try {
    await loadColumn('open');
    lastUpdatedAt.value = new Date();
  } catch (error) {
    // Falha silenciosa aqui: o botão Atualizar continua disponível.
  }
};

// Ao vivo, sem clicar em Atualizar: o mesmo mecanismo da lista de
// conversas. O conector ActionCable (helper/actionCable.js) recebe
// 'conversation.created' e despacha addConversation na store, que commita
// ADD_CONVERSATION; 'conversation.status_changed' e 'conversation.updated'
// chegam como UPDATE_CONVERSATION. A inscrição na store reage a esses dois.
const onConversationCreatedLive = conversation => {
  if (!conversation || !STATUSES.includes(conversation.status)) return;
  const targetKey = keyForConversation(conversation);
  if (inboxFilter.value && Number(inboxFilter.value) !== conversation.inbox_id)
    return;
  if (!matchesAttentionFilter(conversation)) return;
  if (!matchesLabelFilter(conversation)) return;
  if (!matchesColumnPeriod(conversation)) return;
  const alreadyOnBoard = boardKeys.value.some(key =>
    (columns.value[key] || []).some(item => item.id === conversation.id)
  );
  if (alreadyOnBoard) return;
  ensureColumnState(targetKey);
  columns.value[targetKey].unshift(conversation);
  lastUpdatedAt.value = new Date();
};

const onConversationUpdatedLive = conversation => {
  if (!conversation?.id) return;
  const fromStatus = boardKeys.value.find(key =>
    (columns.value[key] || []).some(item => item.id === conversation.id)
  );
  if (!fromStatus) {
    // Mudou fora do quadro (ex.: resolvida na lista de conversas): se
    // voltou para Aberto, cai na coluna sem esperar o Atualizar.
    onConversationCreatedLive(conversation);
    return;
  }
  const toKey = keyForConversation({
    ...columns.value[fromStatus].find(item => item.id === conversation.id),
    ...conversation,
  });
  if (toKey === fromStatus) {
    const index = columns.value[fromStatus].findIndex(
      item => item.id === conversation.id
    );
    if (index > -1) {
      const merged = {
        ...columns.value[fromStatus][index],
        ...conversation,
      };
      // O evento ao vivo traz messages[0] como última mensagem real
      // (sem atividade); espelha na prévia para não ficar a antiga.
      if (conversation.messages?.[0]) {
        merged.last_non_activity_message = conversation.messages[0];
      }
      // Com filtro ativo, quem deixou de casar com ele sai do quadro
      // (ex.: respondemos e o card some de Não respondidas).
      if (matchesAttentionFilter(merged) && matchesLabelFilter(merged)) {
        columns.value[fromStatus][index] = merged;
      } else {
        columns.value[fromStatus] = columns.value[fromStatus].filter(
          item => item.id !== conversation.id
        );
      }
    }
    return;
  }
  columns.value[fromStatus] = columns.value[fromStatus].filter(
    item => item.id !== conversation.id
  );
  if (
    matchesAttentionFilter(conversation) &&
    matchesLabelFilter(conversation)
  ) {
    // Regra da fila: quem muda de coluna cai no fim da fila da coluna
    // nova, sem passar na frente de quem já esperava. Mensagem nova
    // não tira o card da personalizada: a marca continua e ele fica.
    ensureColumnState(toKey);
    columns.value[toKey].push({ ...conversation });
  }
  lastUpdatedAt.value = new Date();
};

const unsubscribeStore = store.subscribe(mutation => {
  if (mutation.type === 'ADD_CONVERSATION') {
    onConversationCreatedLive(mutation.payload);
  }
  if (mutation.type === 'UPDATE_CONVERSATION') {
    onConversationUpdatedLive(mutation.payload);
  }
});

// Cobertura para os casos em que a store não commita a conversa nova: a
// ação addConversation só commita se o filtro de caixa da lista de
// conversas bater. O conector ActionCable também emite
// 'fetch_conversation_stats' em toda criação/mudança de status (o mesmo
// evento que a ChatList escuta), então recarregamos a coluna Aberto com
// debounce, pela mesma API de lista. Nada de endpoint novo.
let openReloadTimer = null;
const scheduleOpenReload = () => {
  if (openReloadTimer || hiddenFixedColumns.value.includes('open')) return;
  openReloadTimer = setTimeout(() => {
    openReloadTimer = null;
    loadOpenColumn();
  }, 1500);
};

useEmitter('fetch_conversation_stats', scheduleOpenReload);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED, loadBoard);

onMounted(async () => {
  resetBulkActions();
  if (!inboxes.value?.length) store.dispatch('inboxes/get').catch(() => {});
  store.dispatch('agents/get').catch(() => {});
  store.dispatch('teams/get').catch(() => {});
  store.dispatch('labels/get').catch(() => {});
  // Nomes dos atributos do contato para o "Ver mais" do card.
  store.dispatch('attributes/get').catch(() => {});
  await loadBoard();
});

onUnmounted(() => {
  unsubscribeStore();
  resetBulkActions();
  selectionMode.value = false;
  if (openReloadTimer) clearTimeout(openReloadTimer);
});

const onRefresh = () => loadBoard();

const onToggleSelect = conversation => {
  const wasSelected = isConversationSelected(conversation.id);
  const countBefore = selectedConversations.value.length;
  if (wasSelected) {
    deSelectConversation(conversation.id, conversation.inbox_id);
  } else {
    selectConversation(conversation.id, conversation.inbox_id);
  }
  // Saiu a última: volta a esconder os quadradinhos.
  if (wasSelected && countBefore <= 1) selectionMode.value = false;
};

const onClearSelection = () => {
  resetBulkActions();
  selectionMode.value = false;
};

// Todas as conversas carregadas no quadro, respeitando busca e
// filtro de caixa atuais.
const onSelectAll = () => {
  const all = visibleBoardKeys.value.flatMap(key =>
    displayedConversations(key)
  );
  if (all.length === 0) return;
  selectAllConversations(true, all);
  selectionMode.value = true;
};

// No modo de seleção o toque alterna a seleção em vez de abrir;
// fora dele, abre a tela suspensa sem sair do quadro.
const onCardOpen = conversation => {
  if (selectionMode.value) {
    onToggleSelect(conversation);
    return;
  }
  quickViewConversation.value = conversation;
};


const onCloseQuickView = () => {
  // Fechar não recarrega o quadro: a tela suspensa avisa cada
  // alteração (lida, resposta, status, prioridade) e só o card
  // afetado é atualizado, sem piscada e sem pedidos ao servidor.
  quickViewConversation.value = null;
};

// Atualiza só o card alterado na tela suspensa: mistura os campos,
// move de coluna se o status mudou e tira do quadro se deixou de
// casar com o filtro ativo.
const applyConversationUpdate = changes => {
  if (!changes?.id) return;
  const fromStatus = boardKeys.value.find(key =>
    (columns.value[key] || []).some(item => item.id === changes.id)
  );
  if (!fromStatus) return;
  const index = columns.value[fromStatus].findIndex(
    item => item.id === changes.id
  );
  const merged = { ...columns.value[fromStatus][index], ...changes };
  columns.value[fromStatus] = columns.value[fromStatus].filter(
    item => item.id !== changes.id
  );
  const toStatus = keyForConversation(merged);
  ensureColumnState(toStatus);
  if (matchesAttentionFilter(merged) && matchesLabelFilter(merged)) {
    if (toStatus === fromStatus) {
      columns.value[toStatus].splice(index, 0, merged);
    } else {
      // Regra da fila: mudou de coluna, vai para o fim da fila.
      columns.value[toStatus].push(merged);
    }
  }
  lastUpdatedAt.value = new Date();
};

const onQuickViewOpenFull = conversation => {
  quickViewConversation.value = null;
  onOpenConversation(conversation);
};

const onOpenConversation = conversation => {
  router.push({
    path: frontendURL(
      conversationUrl({ accountId: accountId.value, id: conversation.id })
    ),
  });
};

// Arrastar entre colunas muda o status pela mesma API da conversa:
// POST /api/v1/accounts/:id/conversations/:id/toggle_status
// (ConversationApi.toggleStatus). Em caso de erro, recarrega o quadro.
// Arrastar para Adiado abre as opções de prazo do adiar existente
// (até a próxima resposta, daqui a uma hora, amanhã, próxima semana,
// próximo mês ou personalizado); cancelar devolve o card recarregando.
const SNOOZE_OPTIONS = [
  {
    value: wootConstants.SNOOZE_OPTIONS.UNTIL_NEXT_REPLY,
    labelKey: 'COMMAND_BAR.COMMANDS.UNTIL_NEXT_REPLY',
  },
  {
    value: wootConstants.SNOOZE_OPTIONS.AN_HOUR_FROM_NOW,
    labelKey: 'COMMAND_BAR.COMMANDS.AN_HOUR_FROM_NOW',
  },
  {
    value: wootConstants.SNOOZE_OPTIONS.UNTIL_TOMORROW,
    labelKey: 'COMMAND_BAR.COMMANDS.UNTIL_TOMORROW',
  },
  {
    value: wootConstants.SNOOZE_OPTIONS.UNTIL_NEXT_WEEK,
    labelKey: 'COMMAND_BAR.COMMANDS.UNTIL_NEXT_WEEK',
  },
  {
    value: wootConstants.SNOOZE_OPTIONS.UNTIL_NEXT_MONTH,
    labelKey: 'COMMAND_BAR.COMMANDS.UNTIL_NEXT_MONTH',
  },
];
const pendingSnoozeConversationId = ref(null);
const showCustomSnooze = ref(false);
const customSnoozeDraft = ref('');

const persistMove = async (status, conversationId, snoozedUntil = null) => {
  try {
    if (isCustomKey(status)) {
      // Personalizada: só marca, o status da conversa não muda.
      await ConversationApi.setLeadColumn({
        conversationId,
        leadColumnId: customIdOf(status),
      });
    } else {
      // Fixa: muda o status e limpa a marca da personalizada.
      await ConversationApi.toggleStatus({
        conversationId,
        status,
        snoozedUntil,
      });
    }
    const moved = columns.value[status].find(item => item.id === conversationId);
    if (!moved && !isCustomKey(status)) {
      // Gavetinha do card: o card ainda está na coluna antiga; a
      // atualização move ele para a coluna do novo status.
      applyConversationUpdate({
        id: conversationId,
        status,
        lead_column_id: null,
        snoozed_until:
          status === 'snoozed' && snoozedUntil
            ? new Date(snoozedUntil * 1000).toISOString()
            : null,
      });
    }
    if (moved) {
      if (isCustomKey(status)) {
        moved.lead_column_id = customIdOf(status);
      } else {
        moved.status = status;
        moved.lead_column_id = null;
        moved.snoozed_until =
          status === 'snoozed' && snoozedUntil
            ? new Date(snoozedUntil * 1000).toISOString()
            : null;
      }
      // Resolver limpa o waiting_since no servidor; espelha aqui para
      // o critério do filtro enxergar o estado novo.
      if (status === 'resolved') moved.waiting_since = 0;
      // Com filtro ativo, quem não casa mais com ele sai do quadro:
      // é o que o filtro significa (ex.: arrastar para Resolvido uma
      // conversa já respondida tira ela de Não respondidas).
      if (!matchesAttentionFilter(moved) || !matchesLabelFilter(moved)) {
        columns.value[status] = columns.value[status].filter(
          item => item.id !== conversationId
        );
      }
    }
    lastUpdatedAt.value = new Date();
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_MOVE_ERROR'));
    await loadBoard();
  }
};

// Posição fracionária entre os vizinhos, para gravar o arrastar
// manual sem renumerar a coluna inteira.
const leadPositionBetween = (previous, next) => {
  const toPosition = card =>
    card?.lead_position === null || card?.lead_position === undefined
      ? NaN
      : Number(card.lead_position);
  const previousPosition = toPosition(previous);
  const nextPosition = toPosition(next);
  if (Number.isFinite(previousPosition) && Number.isFinite(nextPosition)) {
    return (previousPosition + nextPosition) / 2;
  }
  if (Number.isFinite(nextPosition)) return nextPosition - 1024;
  if (Number.isFinite(previousPosition)) return previousPosition + 1024;
  return 1024;
};

const onListChange = async (status, event) => {
  // Arrastar dentro da mesma coluna: fica onde ela soltou e a
  // posição manual é gravada, para continuar ali ao recarregar.
  if (event.moved?.element?.id) {
    const list = columns.value[status];
    const index = list.findIndex(item => item.id === event.moved.element.id);
    if (index < 0) return;
    const position = leadPositionBetween(list[index - 1], list[index + 1]);
    list[index].lead_position = position;
    try {
      await ConversationApi.setLeadPosition({
        conversationId: event.moved.element.id,
        leadPosition: position,
      });
      lastUpdatedAt.value = new Date();
    } catch (error) {
      useAlert(t('KANBAN.CONVERSATION_KANBAN_MOVE_ERROR'));
      await loadBoard();
    }
    return;
  }
  const change = event.added;
  if (!change?.element?.id) return;
  const conversationId = change.element.id;
  // Regra da fila: arrastado para outra coluna, o card cai no fim da
  // fila dela, sem passar na frente de quem já esperava. O servidor
  // grava essa posição de fim de fila ao mudar de coluna; aqui a
  // tela já mostra o card no fim, com a posição correspondente.
  const list = columns.value[status];
  const index = list.findIndex(item => item.id === conversationId);
  if (index > -1 && index < list.length - 1) {
    const [movedCard] = list.splice(index, 1);
    list.push(movedCard);
  }
  const movedCard = list[list.length - 1];
  if (movedCard?.id === conversationId) {
    movedCard.lead_position = leadPositionBetween(list[list.length - 2], null);
  }
  if (status === 'snoozed') {
    pendingSnoozeConversationId.value = conversationId;
    showCustomSnooze.value = false;
    customSnoozeDraft.value = '';
    return;
  }
  await persistMove(status, conversationId);
};

const onChooseSnooze = async snoozeType => {
  const conversationId = pendingSnoozeConversationId.value;
  pendingSnoozeConversationId.value = null;
  if (!conversationId) return;
  await persistMove('snoozed', conversationId, findSnoozeTime(snoozeType));
};

const onChooseCustomSnooze = async () => {
  const when = new Date(customSnoozeDraft.value).getTime();
  if (!when || when <= Date.now()) return;
  const conversationId = pendingSnoozeConversationId.value;
  pendingSnoozeConversationId.value = null;
  if (!conversationId) return;
  await persistMove('snoozed', conversationId, Math.floor(when / 1000));
};

const onCancelSnooze = async () => {
  const wasDragged = columns.value.snoozed?.some(
    item => item.id === pendingSnoozeConversationId.value
  );
  pendingSnoozeConversationId.value = null;
  // Cancelar o adiar da gavetinha não mexe no card; só o arrastar
  // para Adiado precisa devolver o card recarregando.
  if (wasDragged) await loadBoard();
};

// Gavetinha do card: adiar abre as mesmas opções de prazo do
// arrastar para Adiado, sem mover o card antes de escolher.
const onCardSnooze = conversation => {
  pendingSnoozeConversationId.value = conversation.id;
  showCustomSnooze.value = false;
  customSnoozeDraft.value = '';
};

const onCardDeleted = conversation => {
  boardKeys.value.forEach(key => {
    columns.value[key] = (columns.value[key] || []).filter(
      item => item.id !== conversation.id
    );
  });
  lastUpdatedAt.value = new Date();
};

// Gestão das colunas livres (só administrador cria/renomeia/exclui
// e reordena; todo mundo usa). Reordenar vale para o quadro inteiro:
// arrastar o cabeçalho ou mover para esquerda/direita no menu,
// inclusive personalizada entre as fixas.
const showNewColumn = ref(false);
const newColumnName = ref('');
const newColumnColor = ref('#8b5cf6');
const showColumnMenuFor = ref('');
const renamingColumnId = ref(null);
const renameDraft = ref('');
const draggedColumnKey = ref('');
const dragOverColumnKey = ref('');

const onCreateColumn = async () => {
  const name = newColumnName.value.trim();
  if (!name) return;
  try {
    const { data } = await LeadColumnsApi.create({
      name,
      color: newColumnColor.value,
    });
    customColumns.value = [...customColumns.value, data];
    boardOrder.value = [...boardKeys.value];
    ensureColumnState(customKey(data.id));
    showNewColumn.value = false;
    newColumnName.value = '';
    await loadColumn(customKey(data.id));
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_COLUMN_ERROR'));
  }
};

const onRenameColumn = async column => {
  const name = renameDraft.value.trim();
  if (!name) return;
  try {
    const { data } = await LeadColumnsApi.update(column.id, { name });
    customColumns.value = customColumns.value.map(item =>
      item.id === column.id ? data : item
    );
    renamingColumnId.value = null;
    showColumnMenuFor.value = '';
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_COLUMN_ERROR'));
  }
};

const onRecolorColumn = async (column, color) => {
  try {
    const { data } = await LeadColumnsApi.update(column.id, { color });
    customColumns.value = customColumns.value.map(item =>
      item.id === column.id ? data : item
    );
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_COLUMN_ERROR'));
  }
};

const onRecolorFixedColumn = async (status, color) => {
  const previous = { ...fixedColumnColors.value };
  fixedColumnColors.value = { ...previous, [status]: color };
  try {
    const { data } = await LeadColumnsApi.setFixedColors({ [status]: color });
    applyFixedColumnColors(data.fixed_column_colors);
  } catch (error) {
    fixedColumnColors.value = previous;
    useAlert(t('KANBAN.CONVERSATION_KANBAN_COLUMN_ERROR'));
  }
};

const onDeleteColumn = async column => {
  // eslint-disable-next-line no-alert
  if (!window.confirm(t('KANBAN.CONVERSATION_KANBAN_COLUMN_DELETE_CONFIRM')))
    return;
  try {
    await LeadColumnsApi.delete(column.id);
    showColumnMenuFor.value = '';
    // Cards voltam para a coluna do status de cada um.
    await loadBoard();
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_COLUMN_ERROR'));
  }
};

const persistBoardOrder = async order => {
  boardOrder.value = order;
  try {
    const { data } = await LeadColumnsApi.reorder(order);
    boardOrder.value = data.board_order || order;
    customColumns.value = data.payload || customColumns.value;
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_COLUMN_ERROR'));
    await loadCustomColumns();
  }
};

const onMoveColumn = (key, direction) => {
  // Troca com a vizinha visível, para coluna oculta no meio não
  // engolir o movimento; a ordem salva continua a do quadro inteiro.
  const visible = visibleBoardKeys.value;
  const neighbor = visible[visible.indexOf(key) + direction];
  if (!neighbor) return;
  const order = [...boardKeys.value];
  const index = order.indexOf(key);
  const target = order.indexOf(neighbor);
  [order[index], order[target]] = [order[target], order[index]];
  showColumnMenuFor.value = '';
  persistBoardOrder(order);
};

// Segurar o cabeçalho e arrastar a coluna, igual arrasta card. Os
// botões e campos do cabeçalho (menu, filtro, renomear) não arrastam.
const onColumnDragStart = (key, event) => {
  if (
    event.target.closest(
      'button, input, select, textarea, label, form, a, [data-no-column-drag]'
    )
  ) {
    event.preventDefault();
    return;
  }
  draggedColumnKey.value = key;
  event.dataTransfer.effectAllowed = 'move';
  event.dataTransfer.setData('text/plain', key);
};

const onColumnDragEnd = () => {
  draggedColumnKey.value = '';
  dragOverColumnKey.value = '';
};

const onColumnDragOver = key => {
  if (draggedColumnKey.value) dragOverColumnKey.value = key;
};

const onColumnDrop = targetKey => {
  const dragged = draggedColumnKey.value;
  onColumnDragEnd();
  if (!dragged || dragged === targetKey) return;
  const order = boardKeys.value.filter(key => key !== dragged);
  order.splice(order.indexOf(targetKey), 0, dragged);
  persistBoardOrder(order);
};

// Ocultar coluna fixa (só administrador): some do quadro, sem
// excluir e sem mudar o status de ninguém. Quem está marcado numa
// personalizada continua aparecendo nela. Reexibir pelo botão
// discreto de colunas ocultas na barra do quadro.
const showHiddenColumnsMenu = ref(false);

const persistHiddenColumns = async hidden => {
  try {
    const { data } = await LeadColumnsApi.setHidden(hidden);
    hiddenFixedColumns.value = (data.hidden_columns || []).filter(key =>
      STATUSES.includes(key)
    );
    return true;
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_COLUMN_ERROR'));
    return false;
  }
};

const onHideColumn = async status => {
  showColumnMenuFor.value = '';
  if (visibleBoardKeys.value.length <= 1) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_COLUMN_HIDE_LAST'));
    return;
  }
  const confirmKey =
    status === 'pending'
      ? 'KANBAN.CONVERSATION_KANBAN_COLUMN_HIDE_PENDING_CONFIRM'
      : status === 'snoozed'
        ? 'KANBAN.CONVERSATION_KANBAN_COLUMN_HIDE_SNOOZED_CONFIRM'
        : 'KANBAN.CONVERSATION_KANBAN_COLUMN_HIDE_CONFIRM';
  // eslint-disable-next-line no-alert
  if (!window.confirm(t(confirmKey))) return;
  const hidden = [...new Set([...hiddenFixedColumns.value, status])];
  if (await persistHiddenColumns(hidden)) {
    // Limpa os cards carregados da oculta: seleção e contadores só
    // enxergam o que está no quadro.
    columns.value[status] = [];
  }
};

const onShowColumn = async status => {
  const hidden = hiddenFixedColumns.value.filter(key => key !== status);
  if (await persistHiddenColumns(hidden)) {
    showHiddenColumnsMenu.value = hidden.length > 0;
    ensureColumnState(status);
    try {
      await loadColumn(status);
    } catch (error) {
      // Falha silenciosa: o botão Atualizar recarrega o quadro.
    }
  }
};

// Ações em massa atualizam só os cards selecionados, sem recarregar
// o quadro inteiro. A seleção é capturada antes porque a ação limpa
// a seleção ao terminar; se a seleção continuar, a ação falhou (ou
// nada pôde ser feito) e os cards ficam como estavam — o aviso de
// erro já foi mostrado pela própria ação.
const bulkLocal = async (action, applyToCard, onlyIds = null) => {
  const ids = [...selectedConversations.value];
  await action();
  const stillSelected = ids.some(id =>
    selectedConversations.value.includes(id)
  );
  if (stillSelected) return;
  (onlyIds || ids).forEach(id => {
    const changes = applyToCard(id);
    if (changes) applyConversationUpdate({ id, ...changes });
  });
  selectionMode.value = false;
};

const findCard = id =>
  boardKeys.value
    .flatMap(key => columns.value[key] || [])
    .find(item => item.id === id);

const onBulkUpdate = status => {
  // Resolver pode pular conversas sem atributo obrigatório; só as
  // que realmente mudaram são atualizadas no quadro.
  let validIds = null;
  if (status === 'resolved') {
    validIds = selectedConversations.value.filter(id => {
      const card = findCard(id);
      const { hasMissing } = checkMissingAttributes(
        card?.custom_attributes || {},
        card
      );
      return !hasMissing;
    });
  }
  return bulkLocal(
    () => onUpdateConversations(status),
    () => ({
      status,
      // Ação em massa de status tira da coluna personalizada.
      lead_column_id: null,
      ...(status === 'resolved' ? { waiting_since: 0 } : {}),
    }),
    validIds
  );
};
const onBulkAssignAgent = agent =>
  bulkLocal(
    () => onAssignAgent(agent),
    id => ({
      meta: {
        ...findCard(id)?.meta,
        assignee: { id: agent.id, name: agent.name },
        assignee_type: 'User',
      },
    })
  );
const onBulkAssignLabels = labels =>
  bulkLocal(
    () => onAssignLabels(labels),
    id => ({
      labels: [...new Set([...(findCard(id)?.labels || []), ...labels])],
    })
  );
const onBulkRemoveLabels = labels =>
  bulkLocal(
    () => onRemoveLabels(labels),
    id => ({
      labels: (findCard(id)?.labels || []).filter(
        label => !labels.includes(label)
      ),
    })
  );
const onBulkAssignTeam = team =>
  bulkLocal(
    () => onAssignTeamsForBulk(team),
    id => ({
      meta: {
        ...findCard(id)?.meta,
        team: { id: team.id, name: team.name },
      },
    })
  );
</script>

<template>
  <div class="flex h-full flex-col gap-3 overflow-hidden p-4">
    <div class="flex flex-wrap items-center gap-2">
      <h1 class="mr-1 text-xl font-semibold text-slate-900 dark:text-white">
        {{ t('KANBAN.CONVERSATION_KANBAN') }}
      </h1>
      <span
        class="rounded-full bg-violet-100 px-2 py-0.5 text-xs font-medium text-violet-700 dark:bg-violet-900 dark:text-violet-200"
      >
        {{ totalCount }}
      </span>
      <div
        class="relative"
        v-on-click-outside="() => (showInboxMenu = false)"
        @keydown.esc="showInboxMenu = false"
      >
        <button
          type="button"
          :title="t('KANBAN.CONVERSATION_KANBAN_ALL_INBOXES')"
          class="flex items-center gap-1 rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          @click="showInboxMenu = !showInboxMenu"
        >
          <span class="max-w-40 truncate">{{ inboxFilterLabel }}</span>
          <span
            class="i-lucide-chevron-down size-4 shrink-0 transition-transform"
            :class="showInboxMenu ? 'rotate-180' : ''"
          />
        </button>
        <ul
          v-if="showInboxMenu"
          class="absolute left-0 z-20 mt-1 max-h-72 w-56 max-w-[calc(100vw-2rem)] overflow-y-auto rounded-lg border border-slate-200 bg-white py-1 shadow-lg dark:border-slate-700 dark:bg-slate-800"
        >
          <li>
            <button
              type="button"
              class="flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="onSelectInbox('')"
            >
              {{ t('KANBAN.CONVERSATION_KANBAN_ALL_INBOXES') }}
              <span
                v-if="!inboxFilter"
                class="i-lucide-check size-4 shrink-0 text-violet-500 dark:text-violet-300"
              />
            </button>
          </li>
          <li v-for="inbox in inboxes" :key="inbox.id">
            <button
              type="button"
              class="flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="onSelectInbox(inbox.id)"
            >
              <span class="truncate">{{ inbox.name }}</span>
              <span
                v-if="Number(inboxFilter) === inbox.id"
                class="i-lucide-check size-4 shrink-0 text-violet-500 dark:text-violet-300"
              />
            </button>
          </li>
        </ul>
      </div>
      <div
        class="relative"
        v-on-click-outside="() => (showAttentionMenu = false)"
        @keydown.esc="showAttentionMenu = false"
      >
        <button
          type="button"
          :title="attentionFilterTitle"
          class="flex items-center gap-1 rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          :class="
            attentionFilter
              ? 'border-violet-400 text-violet-700 dark:border-violet-500 dark:text-violet-300'
              : ''
          "
          @click="showAttentionMenu = !showAttentionMenu"
        >
          <span class="i-lucide-filter size-4 shrink-0" />
          <!-- "Todas" não mostra palavra: só ícone + setinha. Nome
               aparece quando um filtro específico está ativo. -->
          <span v-if="attentionFilter" class="max-w-40 truncate">
            {{ attentionFilterLabel }}
          </span>
          <span
            class="i-lucide-chevron-down size-4 shrink-0 transition-transform"
            :class="showAttentionMenu ? 'rotate-180' : ''"
          />
        </button>
        <ul
          v-if="showAttentionMenu"
          class="absolute right-0 z-20 mt-1 w-56 max-w-[calc(100vw-2rem)] rounded-lg border border-slate-200 bg-white py-1 shadow-lg dark:border-slate-700 dark:bg-slate-800"
        >
          <li v-for="option in ATTENTION_FILTERS" :key="option.value">
            <button
              type="button"
              class="flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="onSelectAttention(option.value)"
            >
              <span class="truncate">{{ t(option.labelKey) }}</span>
              <span
                v-if="attentionFilter === option.value"
                class="i-lucide-check size-4 shrink-0 text-violet-500 dark:text-violet-300"
              />
            </button>
          </li>
        </ul>
      </div>
      <div
        class="relative"
        v-on-click-outside="() => (showLabelMenu = false)"
        @keydown.esc="showLabelMenu = false"
      >
        <button
          type="button"
          :title="labelFilterTitle"
          class="flex items-center gap-1 rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          :class="
            labelFilter
              ? 'border-violet-400 text-violet-700 dark:border-violet-500 dark:text-violet-300'
              : ''
          "
          @click="showLabelMenu = !showLabelMenu"
        >
          <span class="i-lucide-tag size-4 shrink-0" />
          <!-- Sem etiqueta, só ícone + setinha; com etiqueta, o nome
               dela junto, igual ao filtro de atenção. -->
          <span v-if="labelFilter" class="max-w-32 truncate">
            {{ labelFilter }}
          </span>
          <span
            class="i-lucide-chevron-down size-4 shrink-0 transition-transform"
            :class="showLabelMenu ? 'rotate-180' : ''"
          />
        </button>
        <ul
          v-if="showLabelMenu"
          class="absolute right-0 z-20 mt-1 max-h-72 w-56 max-w-[calc(100vw-2rem)] overflow-y-auto rounded-lg border border-slate-200 bg-white py-1 shadow-lg dark:border-slate-700 dark:bg-slate-800"
        >
          <li>
            <button
              type="button"
              class="flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="onSelectLabel('')"
            >
              {{ t('KANBAN.CONVERSATION_KANBAN_ALL_LABELS') }}
              <span
                v-if="!labelFilter"
                class="i-lucide-check size-4 shrink-0 text-violet-500 dark:text-violet-300"
              />
            </button>
          </li>
          <li v-for="label in accountLabels" :key="label.id">
            <button
              type="button"
              class="flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="onSelectLabel(label.title)"
            >
              <span class="flex min-w-0 items-center gap-2">
                <!-- Cor da etiqueta vem do dado. -->
                <span
                  class="size-2.5 shrink-0 rounded-full"
                  :style="{ backgroundColor: label.color }"
                />
                <span class="truncate">{{ label.title }}</span>
              </span>
              <span
                v-if="labelFilter === label.title"
                class="i-lucide-check size-4 shrink-0 text-violet-500 dark:text-violet-300"
              />
            </button>
          </li>
        </ul>
      </div>
      <button
        v-if="!showSearch"
        type="button"
        :title="t('KANBAN.CONVERSATION_KANBAN_SEARCH')"
        class="rounded-lg border border-slate-300 bg-white p-2 text-slate-600 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-300 dark:hover:bg-slate-700"
        @click="onShowSearch"
      >
        <span class="i-lucide-search size-4" />
      </button>
      <div v-else class="flex items-center gap-1">
        <input
          ref="searchInput"
          v-model="searchQuery"
          type="text"
          :placeholder="t('KANBAN.CONVERSATION_KANBAN_SEARCH')"
          class="w-48 rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          @keyup.esc="onHideSearch"
        />
        <button
          type="button"
          :title="t('KANBAN.CONVERSATION_KANBAN_SEARCH_CLOSE')"
          class="rounded-lg p-2 text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-700"
          @click="onHideSearch"
        >
          <span class="i-lucide-x size-4" />
        </button>
      </div>
      <GlobalSearchButton
        button-class="grid size-10 shrink-0 place-content-center rounded-lg border border-slate-300 bg-white text-slate-600 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-300 dark:hover:bg-slate-700"
      />
      <button
        type="button"
        :title="t('KANBAN.STALE_SETTINGS')"
        class="rounded-lg border border-slate-300 bg-white p-2 text-slate-600 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-300 dark:hover:bg-slate-700"
        @click="showStaleSettings = true; staleDialogRef?.open()"
      >
        <span class="i-lucide-settings size-4" />
      </button>
      <Dialog
        ref="staleDialogRef"
        :title="t('KANBAN.STALE_ALERTS')"
        @close="showStaleSettings = false"
      >
        <StaleAlertsSettings v-if="showStaleSettings" />
      </Dialog>
      <span
        v-if="lastUpdatedLabel"
        class="text-xs text-n-slate-11"
      >
        {{ lastUpdatedLabel }}
      </span>
      <div
        v-if="isAdministrator && hiddenFixedColumns.length > 0"
        class="relative ml-auto"
        v-on-click-outside="() => (showHiddenColumnsMenu = false)"
        @keydown.esc="showHiddenColumnsMenu = false"
      >
        <button
          type="button"
          :title="t('KANBAN.CONVERSATION_KANBAN_HIDDEN_COLUMNS')"
          class="flex items-center gap-1 rounded-lg border border-slate-300 px-2.5 py-2 text-sm text-slate-600 hover:bg-slate-50 dark:border-slate-600 dark:text-slate-300 dark:hover:bg-slate-700"
          @click="showHiddenColumnsMenu = !showHiddenColumnsMenu"
        >
          <span class="i-lucide-eye-off size-4 shrink-0" />
          {{ hiddenFixedColumns.length }}
        </button>
        <div
          v-if="showHiddenColumnsMenu"
          class="absolute right-0 z-30 mt-1 w-56 max-w-[calc(100vw-2rem)] rounded-lg border border-slate-200 bg-white py-1 shadow-lg dark:border-slate-700 dark:bg-slate-800"
        >
          <p
            class="px-3 py-1.5 text-xs font-medium text-n-slate-11"
          >
            {{ t('KANBAN.CONVERSATION_KANBAN_HIDDEN_COLUMNS') }}
          </p>
          <button
            v-for="status in hiddenFixedColumns"
            :key="status"
            type="button"
            class="flex w-full items-center gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
            @click="onShowColumn(status)"
          >
            <span class="i-lucide-eye size-4 shrink-0" />
            <span
              :title="t('KANBAN.CONVERSATION_KANBAN_COLUMN_FIXED')"
              class="i-lucide-pin size-3.5 shrink-0 opacity-70"
            />
            <span class="min-w-0 flex-1 truncate">
              {{ t(`KANBAN.CONVERSATION_KANBAN_${status.toUpperCase()}`) }}
            </span>
            <span class="text-xs text-violet-600 dark:text-violet-300">
              {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_SHOW') }}
            </span>
          </button>
        </div>
      </div>
      <div
        v-if="isAdministrator"
        class="relative"
        :class="hiddenFixedColumns.length > 0 ? '' : 'ml-auto'"
      >
        <button
          type="button"
          class="flex items-center gap-1 rounded-lg border border-violet-400 px-3 py-2 text-sm font-medium text-violet-700 hover:bg-violet-50 dark:border-violet-500 dark:text-violet-300 dark:hover:bg-violet-900"
          @click="showNewColumn = !showNewColumn"
        >
          <span class="i-lucide-plus size-4 shrink-0" />
          {{ t('KANBAN.CONVERSATION_KANBAN_NEW_COLUMN') }}
        </button>
        <form
          v-if="showNewColumn"
          class="absolute right-0 z-30 mt-1 flex w-64 max-w-[calc(100vw-2rem)] flex-col gap-2 rounded-lg border border-slate-200 bg-white p-3 shadow-lg dark:border-slate-700 dark:bg-slate-800"
          @submit.prevent="onCreateColumn"
        >
          <input
            v-model="newColumnName"
            type="text"
            maxlength="60"
            :placeholder="t('KANBAN.CONVERSATION_KANBAN_COLUMN_NAME')"
            class="rounded-md border border-slate-300 px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-900 dark:text-slate-100"
          />
          <label
            class="flex items-center justify-between gap-2 text-sm text-slate-600 dark:text-slate-300"
          >
            {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_COLOR') }}
            <input
              v-model="newColumnColor"
              type="color"
              class="h-8 w-12 cursor-pointer rounded-md border border-slate-300 dark:border-slate-600"
            />
          </label>
          <button
            type="submit"
            :disabled="!newColumnName.trim()"
            class="rounded-md bg-violet-500 px-3 py-2 text-sm font-medium text-white disabled:opacity-50"
          >
            {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_CREATE') }}
          </button>
        </form>
      </div>
      <button
        type="button"
        :disabled="isLoading"
        class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
        :class="isAdministrator ? '' : 'ml-auto'"
        @click="onRefresh"
      >
        {{ t('KANBAN.CONVERSATION_KANBAN_REFRESH') }}
      </button>
    </div>

    <div
      v-if="selectedConversations.length > 0"
      class="flex flex-wrap items-center gap-2 rounded-xl border border-violet-300 bg-violet-100 px-3 py-2 text-violet-900 dark:border-violet-600 dark:bg-violet-900 dark:text-white"
    >
      <span class="text-sm font-medium">
        {{
          t('KANBAN.CONVERSATION_KANBAN_SELECTED', {
            count: selectedConversations.length,
          })
        }}
      </span>
      <button
        type="button"
        class="text-sm font-medium text-violet-700 underline dark:text-violet-200"
        @click="onSelectAll"
      >
        {{ t('KANBAN.CONVERSATION_KANBAN_SELECT_ALL') }}
      </button>
      <button
        type="button"
        class="text-sm font-medium text-violet-700 underline dark:text-violet-200"
        @click="onClearSelection"
      >
        {{ t('KANBAN.CONVERSATION_KANBAN_CLEAR_SELECTION') }}
      </button>
      <div class="flex flex-wrap items-center gap-2">
        <BulkLabelActions
          :show-label="allDisplayedSelected"
          @assign="onBulkAssignLabels"
        />
        <BulkLabelActions
          action="remove"
          :show-label="allDisplayedSelected"
          :applied-labels="appliedLabelsForSelection"
          @remove="onBulkRemoveLabels"
        />
        <BulkUpdateActions
          :show-label="allDisplayedSelected"
          @update="onBulkUpdate"
        />
        <BulkAgentActions
          :show-label="allDisplayedSelected"
          :selected-inboxes="selectedInboxes"
          :conversation-count="selectedConversations.length"
          @select="onBulkAssignAgent"
        />
        <BulkTeamActions
          :show-label="allDisplayedSelected"
          :conversation-count="selectedConversations.length"
          @select="onBulkAssignTeam"
        />
      </div>
    </div>

    <div
      v-if="isLoading && !hasLoadedOnce"
      class="flex flex-1 items-center justify-center"
    >
      <Spinner />
    </div>
    <div v-else class="flex min-h-0 flex-1 gap-4 overflow-x-auto pb-2">
      <section
        v-for="status in visibleBoardKeys"
        :key="status"
        class="atto-kanban-column flex w-[85vw] max-w-80 shrink-0 flex-col rounded-2xl border p-1 transition-opacity"
        :class="[
          isCustomKey(status)
            ? 'border-slate-200 bg-slate-50/70 dark:border-white/10 dark:bg-[#0a1020]/70'
            : fixedStyle(status).column,
          draggedColumnKey === status ? 'opacity-50' : '',
          dragOverColumnKey === status && draggedColumnKey !== status
            ? 'ring-2 ring-violet-400 ring-inset'
            : '',
        ]"
        @dragover.prevent="onColumnDragOver(status)"
        @drop="onColumnDrop(status)"
      >
        <header
          :draggable="isAdministrator"
          :title="
            isAdministrator
              ? t('KANBAN.CONVERSATION_KANBAN_COLUMN_DRAG')
              : undefined
          "
          class="border-t-4 px-2.5 py-2.5"
          :class="[
            isAdministrator
              ? 'cursor-grab select-none active:cursor-grabbing'
              : '',
            isCustomKey(status)
              ? 'uppercase tracking-wide text-slate-900 dark:text-slate-100'
              : fixedStyle(status).header,
          ]"
          @dragstart="onColumnDragStart(status, $event)"
          @dragend="onColumnDragEnd"
          :style="
            isCustomKey(status)
              ? {
                  borderTopColor: columnDescriptor(status).custom?.color,
                }
              : undefined
          "
        >
          <div class="flex items-center justify-between gap-2">
            <span
              v-if="isAdministrator"
              aria-hidden="true"
              class="i-lucide-grip-vertical size-4 shrink-0 opacity-70"
            />
            <h2 class="atto-kanban-stage-title min-w-0 truncate">
              {{
                isCustomKey(status)
                  ? columnDescriptor(status).custom?.name
                  : t(`KANBAN.CONVERSATION_KANBAN_${status.toUpperCase()}`)
              }}
            </h2>
            <!-- Selo para bater o olho: alfinete = coluna fixa, que
                 muda o status; pessoa = coluna criada por ela, que
                 não muda o status. Resolve os dois "Pendente". -->
            <span
              :title="
                isCustomKey(status)
                  ? t('KANBAN.CONVERSATION_KANBAN_COLUMN_OWN')
                  : t('KANBAN.CONVERSATION_KANBAN_COLUMN_FIXED')
              "
              class="atto-kanban-stage-action flex size-6 shrink-0 items-center justify-center rounded-full"
            >
              <span
                aria-hidden="true"
                class="size-3.5 shrink-0"
                :class="
                  isCustomKey(status) ? 'i-lucide-user-round' : 'i-lucide-pin'
                "
              />
            </span>
            <div
              v-if="isAdministrator"
              class="relative"
              v-on-click-outside="() => (showColumnMenuFor = '')"
              @keydown.esc="showColumnMenuFor = ''"
            >
              <button
                type="button"
                :title="t('KANBAN.CONVERSATION_KANBAN_COLUMN_MENU')"
                class="atto-kanban-stage-action flex size-7 items-center justify-center rounded-md"
                @click="
                  showColumnMenuFor =
                    showColumnMenuFor === status ? '' : status
                "
              >
                <span class="i-lucide-ellipsis-vertical size-4 shrink-0" />
              </button>
              <div
                v-if="showColumnMenuFor === status"
                class="absolute right-0 z-30 mt-1 w-56 rounded-lg border border-slate-200 bg-white py-1 font-normal shadow-lg dark:border-slate-700 dark:bg-slate-800"
              >
                <button
                  type="button"
                  class="flex w-full items-center gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 disabled:opacity-40 dark:text-slate-200 dark:hover:bg-slate-700"
                  :disabled="visibleBoardKeys.indexOf(status) === 0"
                  @click="onMoveColumn(status, -1)"
                >
                  <span class="i-lucide-arrow-left size-4 shrink-0" />
                  {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_MOVE_LEFT') }}
                </button>
                <button
                  type="button"
                  class="flex w-full items-center gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 disabled:opacity-40 dark:text-slate-200 dark:hover:bg-slate-700"
                  :disabled="
                    visibleBoardKeys.indexOf(status) ===
                    visibleBoardKeys.length - 1
                  "
                  @click="onMoveColumn(status, 1)"
                >
                  <span class="i-lucide-arrow-right size-4 shrink-0" />
                  {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_MOVE_RIGHT') }}
                </button>
                <div
                  v-if="!isCustomKey(status)"
                  class="border-t border-slate-200 px-3 py-2 dark:border-slate-700"
                >
                  <p class="mb-2 text-sm text-slate-700 dark:text-slate-200">
                    {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_COLOR') }}
                  </p>
                  <div class="flex flex-wrap gap-1.5">
                    <button
                      v-for="(style, color) in FIXED_COLOR_STYLES"
                      :key="color"
                      type="button"
                      :title="t(`KANBAN.CONVERSATION_KANBAN_COLUMN_COLOR_${color.toUpperCase()}`)"
                      :aria-label="t(`KANBAN.CONVERSATION_KANBAN_COLUMN_COLOR_${color.toUpperCase()}`)"
                      class="flex size-7 items-center justify-center rounded-full border-2 text-slate-900"
                      :class="style.swatch"
                      @click="onRecolorFixedColumn(status, color)"
                    >
                      <span
                        v-if="fixedColumnColors[status] === color"
                        class="i-lucide-check size-4 shrink-0"
                      />
                    </button>
                  </div>
                </div>
                <button
                  v-if="!isCustomKey(status)"
                  type="button"
                  class="flex w-full items-center gap-2 border-t border-slate-200 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-700"
                  @click="onHideColumn(status)"
                >
                  <span class="i-lucide-eye-off size-4 shrink-0" />
                  {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_HIDE') }}
                </button>
                <template v-if="isCustomKey(status)">
                  <div
                    class="border-t border-slate-200 px-3 py-2 dark:border-slate-700"
                  >
                    <form
                      v-if="
                        renamingColumnId === columnDescriptor(status).custom?.id
                      "
                      class="flex gap-1"
                      @submit.prevent="
                        onRenameColumn(columnDescriptor(status).custom)
                      "
                    >
                      <input
                        v-model="renameDraft"
                        type="text"
                        maxlength="60"
                        class="min-w-0 flex-1 rounded-md border border-slate-300 px-2 py-1.5 text-sm dark:border-slate-600 dark:bg-slate-900 dark:text-slate-100"
                      />
                      <button
                        type="submit"
                        class="rounded-md bg-violet-500 px-2 py-1.5 text-sm font-medium text-white"
                      >
                        {{ t('KANBAN.CONVERSATION_KANBAN_PERIOD_APPLY') }}
                      </button>
                    </form>
                    <button
                      v-else
                      type="button"
                      class="flex w-full items-center gap-2 text-left text-sm text-slate-700 dark:text-slate-200"
                      @click="
                        renamingColumnId =
                          columnDescriptor(status).custom?.id;
                        renameDraft =
                          columnDescriptor(status).custom?.name || '';
                      "
                    >
                      <span class="i-lucide-pencil size-4 shrink-0" />
                      {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_RENAME') }}
                    </button>
                    <label
                      class="mt-2 flex items-center justify-between gap-2 text-sm text-slate-700 dark:text-slate-200"
                    >
                      {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_COLOR') }}
                      <input
                        type="color"
                        :value="columnDescriptor(status).custom?.color"
                        class="h-8 w-12 cursor-pointer rounded-md border border-slate-300 dark:border-slate-600"
                        @change="
                          onRecolorColumn(
                            columnDescriptor(status).custom,
                            $event.target.value
                          )
                        "
                      />
                    </label>
                  </div>
                  <button
                    type="button"
                    class="flex w-full items-center gap-2 border-t border-slate-200 px-3 py-2 text-left text-sm text-rose-600 dark:text-rose-300 hover:bg-rose-50 dark:border-slate-700 dark:hover:bg-rose-900/30"
                    @click="onDeleteColumn(columnDescriptor(status).custom)"
                  >
                    <span class="i-lucide-trash-2 size-4 shrink-0" />
                    {{ t('KANBAN.CONVERSATION_KANBAN_COLUMN_DELETE') }}
                  </button>
                </template>
              </div>
            </div>
            <div
              class="relative ml-auto"
              v-on-click-outside="() => (showPeriodMenuFor = '')"
              @keydown.esc="showPeriodMenuFor = ''"
            >
              <button
                type="button"
                :title="`${t('KANBAN.CONVERSATION_KANBAN_PERIOD_FILTER')}: ${periodLabel(status)}`"
                class="atto-kanban-stage-action relative flex size-7 items-center justify-center rounded-md"
                @click="
                  showPeriodMenuFor =
                    showPeriodMenuFor === status ? '' : status
                "
              >
                <span class="i-lucide-filter size-4 shrink-0" />
                <span
                  v-if="columnPeriods[status].value !== 'all'"
                  class="absolute -right-0.5 -top-0.5 size-2 rounded-full bg-rose-500"
                />
              </button>
              <div
                v-if="showPeriodMenuFor === status"
                class="absolute right-0 z-20 mt-1 w-48 rounded-lg border border-slate-200 bg-white py-1 font-normal shadow-lg dark:border-slate-700 dark:bg-slate-800"
              >
                <ul>
                  <li v-for="option in COLUMN_PERIODS" :key="option.value">
                    <button
                      type="button"
                      class="flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
                      @click="onSelectColumnPeriod(status, option.value)"
                    >
                      <span class="truncate">{{ t(option.labelKey) }}</span>
                      <span
                        v-if="columnPeriods[status].value === option.value"
                        class="i-lucide-check size-4 shrink-0 text-rose-500 dark:text-rose-300"
                      />
                    </button>
                  </li>
                </ul>
                <div
                  v-if="columnPeriods[status].value === 'custom'"
                  class="flex flex-col gap-2 border-t border-slate-200 px-3 py-2 dark:border-slate-700"
                >
                  <label
                    class="flex flex-col gap-1 text-xs text-slate-600 dark:text-slate-300"
                  >
                    {{ t('KANBAN.CONVERSATION_KANBAN_PERIOD_START') }}
                    <input
                      v-model="customPeriodDraft.start"
                      type="date"
                      class="rounded-md border border-slate-300 px-2 py-1.5 text-sm dark:border-slate-600 dark:bg-slate-900 dark:text-slate-100"
                    />
                  </label>
                  <label
                    class="flex flex-col gap-1 text-xs text-slate-600 dark:text-slate-300"
                  >
                    {{ t('KANBAN.CONVERSATION_KANBAN_PERIOD_END') }}
                    <input
                      v-model="customPeriodDraft.end"
                      type="date"
                      class="rounded-md border border-slate-300 px-2 py-1.5 text-sm dark:border-slate-600 dark:bg-slate-900 dark:text-slate-100"
                    />
                  </label>
                  <button
                    type="button"
                    class="rounded-md bg-rose-700 px-3 py-1.5 text-sm font-medium text-white disabled:opacity-50"
                    :disabled="!customPeriodDraft.start || !customPeriodDraft.end"
                    @click="onApplyCustomPeriod(status)"
                  >
                    {{ t('KANBAN.CONVERSATION_KANBAN_PERIOD_APPLY') }}
                  </button>
                </div>
              </div>
            </div>
            <span
              class="atto-kanban-count rounded-full px-2 py-0.5 text-xs font-semibold"
              :class="
                isCustomKey(status)
                  ? 'bg-black/15 dark:bg-white/20'
                  : fixedStyle(status).badge
              "
            >
              {{ displayedConversations(status).length }}
            </span>
          </div>
        </header>
        <!-- Arrastar só pelo nome/cabeçalho do card (handle), como ela
          pediu: clicar na mensagem ou no "Ler mais" abre a janela
          flutuante, e o resto do card não arrasta. -->
        <Draggable
          :list="displayedConversations(status)"
          group="conversation-kanban"
          item-key="id"
          :disabled="isSearching"
          handle=".card-drag-handle"
          :touch-start-threshold="8"
          filter=".leads-no-drag"
          :prevent-on-filter="false"
          class="flex min-h-24 flex-1 flex-col gap-2 overflow-y-auto p-2"
          @change="onListChange(status, $event)"
          @scroll="onColumnScroll(status, $event)"
        >
          <template #item="{ element: conversation }">
            <ConversationKanbanCard
              :stage-color="cardStageColor(status)"
              :conversation="conversation"
              :inbox="inboxById(conversation.inbox_id)"
              :account-labels="accountLabels"
              :selected="isConversationSelected(conversation.id)"
              :selection-mode="selectionMode"
              @open="onCardOpen"
              @toggle-select="onToggleSelect"
              @conversation-updated="applyConversationUpdate"
              @snooze="onCardSnooze"
              @deleted="onCardDeleted"
            />
          </template>
        </Draggable>
        <div
          v-if="loadingMoreByStatus[status]"
          class="flex items-center justify-center gap-2 px-3 pb-3 text-xs text-n-slate-11"
        >
          <Spinner :size="14" />
          {{ t('KANBAN.CONVERSATION_KANBAN_LOADING_MORE') }}
        </div>
        <p
          v-if="displayedConversations(status).length === 0"
          class="atto-kanban-empty px-3 pb-3 text-center text-sm"
        >
          {{ t('KANBAN.CONVERSATION_KANBAN_EMPTY') }}
        </p>
      </section>
    </div>
    <div
      v-if="pendingSnoozeConversationId"
      class="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4"
      @keydown.esc="onCancelSnooze"
    >
      <div
        class="w-full max-w-sm rounded-xl bg-white p-4 shadow-xl dark:bg-slate-800"
        role="dialog"
        aria-modal="true"
        :aria-label="t('CONVERSATION.CUSTOM_SNOOZE.TITLE')"
      >
        <h2
          class="mb-3 text-base font-semibold text-slate-900 dark:text-white"
        >
          {{ t('CONVERSATION.CUSTOM_SNOOZE.TITLE') }}
        </h2>
        <div class="flex flex-col gap-1">
          <button
            v-for="option in SNOOZE_OPTIONS"
            :key="option.value"
            type="button"
            class="flex items-center gap-2 rounded-lg px-3 py-2.5 text-left text-sm text-slate-700 hover:bg-amber-50 dark:text-slate-200 dark:hover:bg-slate-700"
            @click="onChooseSnooze(option.value)"
          >
            <span class="i-lucide-alarm-clock size-4 shrink-0 text-amber-600 dark:text-amber-300" />
            {{ t(option.labelKey) }}
          </button>
          <button
            type="button"
            class="flex items-center gap-2 rounded-lg px-3 py-2.5 text-left text-sm text-slate-700 hover:bg-amber-50 dark:text-slate-200 dark:hover:bg-slate-700"
            @click="showCustomSnooze = !showCustomSnooze"
          >
            <span class="i-lucide-calendar-clock size-4 shrink-0 text-amber-600 dark:text-amber-300" />
            {{ t('COMMAND_BAR.COMMANDS.UNTIL_CUSTOM_TIME') }}
          </button>
          <div v-if="showCustomSnooze" class="flex flex-col gap-2 px-3 py-2">
            <input
              v-model="customSnoozeDraft"
              type="datetime-local"
              class="w-full rounded-md border border-slate-300 px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-900 dark:text-slate-100"
            />
            <button
              type="button"
              class="rounded-md bg-amber-700 px-3 py-2 text-sm font-medium text-white disabled:opacity-50"
              :disabled="!customSnoozeDraft"
              @click="onChooseCustomSnooze"
            >
              {{ t('CONVERSATION.CUSTOM_SNOOZE.APPLY') }}
            </button>
          </div>
        </div>
        <button
          type="button"
          class="mt-3 w-full rounded-lg px-3 py-2 text-sm font-medium text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-700"
          @click="onCancelSnooze"
        >
          {{ t('CONVERSATION.CUSTOM_SNOOZE.CANCEL') }}
        </button>
      </div>
    </div>
    <ConversationQuickView
      v-if="quickViewConversation"
      :conversation="quickViewConversation"
      :inbox="inboxById(quickViewConversation.inbox_id)"
      @close="onCloseQuickView"
      @conversation-updated="applyConversationUpdate"
      @open-full="onQuickViewOpenFull"
    />
  </div>
</template>

<style scoped>
/* atto-kanban-site-v46: mesma cara do site do kanban de Negocios,
   sem valor/total em dinheiro nos Leads. */
.atto-kanban-column {
  background-color: #e8edfb !important;
  border-color: #c7d2fe !important;
}
.atto-kanban-column header {
  border-top-color: transparent !important;
}
.atto-kanban-stage-title {
  color: #6d28d9;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.08em;
  text-transform: uppercase;
}
.atto-kanban-stage-action {
  background-color: transparent !important;
  color: #475569;
}
.atto-kanban-stage-action:hover {
  background-color: rgba(100, 116, 139, 0.12) !important;
}
.atto-kanban-empty {
  color: #64748b;
}
:global(.dark) .atto-kanban-column {
  background-color: #0b1022 !important;
  border-color: rgba(255, 255, 255, 0.14) !important;
}
:global(.dark) .atto-kanban-stage-title {
  color: #c4b5fd;
}
:global(.dark) .atto-kanban-stage-action {
  color: #cbd5e1;
}
:global(.dark) .atto-kanban-stage-action:hover {
  background-color: rgba(255, 255, 255, 0.1) !important;
}
:global(.dark) .atto-kanban-empty {
  color: #94a3b8;
}
:global(.dark) :global(.dark) :global(.dark) :global(.dark) </style>
