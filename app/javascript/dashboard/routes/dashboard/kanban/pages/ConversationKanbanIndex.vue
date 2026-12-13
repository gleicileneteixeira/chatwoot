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
import { conversationUrl, frontendURL } from 'dashboard/helper/URLHelper';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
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

const STATUSES = ['open', 'pending', 'resolved'];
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
// Cabeçalho da coluna em cor sólida e alto contraste nos dois modos:
// claro pastel sólido com texto escuro, escuro sólido com texto branco.
// Sem opacidade: no print da usuária o "Aberto" estava claro sobre
// claro e quase não dava para ler.
const columnStyle = {
  open: {
    column:
      'bg-violet-50/70 dark:bg-violet-950/25 border-violet-200 dark:border-violet-900',
    header: 'bg-violet-200 dark:bg-violet-800 text-violet-900 dark:text-white',
    bar: 'border-violet-500',
    badge: 'bg-violet-500 text-white',
  },
  pending: {
    column:
      'bg-teal-50/70 dark:bg-teal-950/25 border-teal-200 dark:border-teal-900',
    header: 'bg-teal-200 dark:bg-teal-800 text-teal-900 dark:text-white',
    bar: 'border-teal-500',
    badge: 'bg-teal-500 text-white',
  },
  resolved: {
    column:
      'bg-rose-50/70 dark:bg-rose-950/25 border-rose-200 dark:border-rose-900',
    header: 'bg-rose-200 dark:bg-rose-800 text-rose-900 dark:text-white',
    bar: 'border-rose-500',
    badge: 'bg-rose-500 text-white',
  },
};

const columns = ref({ open: [], pending: [], resolved: [] });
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
const pageByStatus = ref({ open: 1, pending: 1, resolved: 1 });
const hasMoreByStatus = ref({ open: true, pending: true, resolved: true });
const loadingMoreByStatus = ref({
  open: false,
  pending: false,
  resolved: false,
});
const showSearch = ref(false);
const searchInput = ref(null);
const showInboxMenu = ref(false);
const attentionFilter = ref('');
const showAttentionMenu = ref(false);
// Filtro por etiqueta da conversa (ex.: follow-up): '' é todas.
const labelFilter = ref('');
const showLabelMenu = ref(false);
// Sem quadradinho no card até segurar: o modo de seleção só entra
// com o toque longo no card.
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
const totalCount = computed(
  () =>
    columns.value.open.length +
    columns.value.pending.length +
    columns.value.resolved.length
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

const appliedLabelsForSelection = computed(() => {
  const applied = new Set();
  selectedConversations.value.forEach(id => {
    const conversation = STATUSES.flatMap(status => columns.value[status]).find(
      item => item.id === id
    );
    (conversation?.labels || []).forEach(label => applied.add(label));
  });
  return Array.from(applied);
});

// Lista de conversas pela API que a lista de conversas já usa:
// GET /api/v1/accounts/:id/conversations?status=&inbox_id=&page=1&per_page=15
// (ConversationApi.get). 15 por coluna, as mais recentes primeiro; o
// resto vem rolando a coluna (loadMore).
const loadColumn = async (status, page = 1) => {
  const { data } = await ConversationApi.get({
    status,
    inboxId: inboxFilter.value ? Number(inboxFilter.value) : undefined,
    assigneeType: 'all',
    attentionFilter: attentionFilter.value || undefined,
    labels: labelFilter.value ? [labelFilter.value] : undefined,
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

const loadBoard = async () => {
  isLoading.value = true;
  pageByStatus.value = { open: 1, pending: 1, resolved: 1 };
  hasMoreByStatus.value = { open: true, pending: true, resolved: true };
  const loads = STATUSES.map(status => loadColumn(status));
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
  if (inboxFilter.value && Number(inboxFilter.value) !== conversation.inbox_id)
    return;
  if (!matchesAttentionFilter(conversation)) return;
  if (!matchesLabelFilter(conversation)) return;
  const alreadyOnBoard = STATUSES.some(status =>
    columns.value[status].some(item => item.id === conversation.id)
  );
  if (alreadyOnBoard) return;
  columns.value[conversation.status].unshift(conversation);
  lastUpdatedAt.value = new Date();
};

const onConversationUpdatedLive = conversation => {
  if (!conversation?.id) return;
  const fromStatus = STATUSES.find(status =>
    (columns.value[status] || []).some(item => item.id === conversation.id)
  );
  if (!fromStatus) {
    // Mudou fora do quadro (ex.: resolvida na lista de conversas): se
    // voltou para Aberto, cai na coluna sem esperar o Atualizar.
    onConversationCreatedLive(conversation);
    return;
  }
  if (conversation.status === fromStatus) {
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
    STATUSES.includes(conversation.status) &&
    matchesAttentionFilter(conversation) &&
    matchesLabelFilter(conversation)
  ) {
    columns.value[conversation.status].unshift({
      ...conversation,
      status: conversation.status,
    });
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
  if (openReloadTimer) return;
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
  const all = STATUSES.flatMap(status => displayedConversations(status));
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

const onCardLongPress = conversation => {
  selectionMode.value = true;
  if (!isConversationSelected(conversation.id)) {
    selectConversation(conversation.id, conversation.inbox_id);
  }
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
  const fromStatus = STATUSES.find(status =>
    (columns.value[status] || []).some(item => item.id === changes.id)
  );
  if (!fromStatus) return;
  const index = columns.value[fromStatus].findIndex(
    item => item.id === changes.id
  );
  const merged = { ...columns.value[fromStatus][index], ...changes };
  columns.value[fromStatus] = columns.value[fromStatus].filter(
    item => item.id !== changes.id
  );
  const toStatus = STATUSES.includes(merged.status)
    ? merged.status
    : fromStatus;
  if (matchesAttentionFilter(merged) && matchesLabelFilter(merged)) {
    if (toStatus === fromStatus) {
      columns.value[toStatus].splice(index, 0, merged);
    } else {
      columns.value[toStatus].unshift(merged);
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
const onListChange = async (status, event) => {
  const change = event.added;
  if (!change?.element?.id) return;
  const conversationId = change.element.id;
  try {
    await ConversationApi.toggleStatus({ conversationId, status });
    const moved = columns.value[status].find(item => item.id === conversationId);
    if (moved) {
      moved.status = status;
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
  STATUSES.flatMap(status => columns.value[status]).find(
    item => item.id === id
  );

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
                class="i-lucide-check size-4 shrink-0 text-violet-500"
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
                class="i-lucide-check size-4 shrink-0 text-violet-500"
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
                class="i-lucide-check size-4 shrink-0 text-violet-500"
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
                class="i-lucide-check size-4 shrink-0 text-violet-500"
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
                class="i-lucide-check size-4 shrink-0 text-violet-500"
              />
            </button>
          </li>
        </ul>
      </div>
      <button
        v-if="!showSearch"
        type="button"
        :title="t('KANBAN.CONVERSATION_KANBAN_SEARCH')"
        class="rounded-lg border border-slate-300 bg-white p-2 text-slate-500 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-300 dark:hover:bg-slate-700"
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
          class="rounded-lg p-2 text-slate-500 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-700"
          @click="onHideSearch"
        >
          <span class="i-lucide-x size-4" />
        </button>
      </div>
      <span
        v-if="lastUpdatedLabel"
        class="text-xs text-slate-400 dark:text-slate-500"
      >
        {{ lastUpdatedLabel }}
      </span>
      <button
        type="button"
        :disabled="isLoading"
        class="ml-auto rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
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
        <BulkLabelActions @assign="onBulkAssignLabels" />
        <BulkLabelActions
          action="remove"
          :applied-labels="appliedLabelsForSelection"
          @remove="onBulkRemoveLabels"
        />
        <BulkUpdateActions @update="onBulkUpdate" />
        <BulkAgentActions
          :selected-inboxes="selectedInboxes"
          :conversation-count="selectedConversations.length"
          @select="onBulkAssignAgent"
        />
        <BulkTeamActions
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
        v-for="status in STATUSES"
        :key="status"
        class="flex w-[85vw] max-w-80 shrink-0 flex-col rounded-xl border"
        :class="columnStyle[status].column"
      >
        <header
          class="rounded-t-xl border-t-4 px-3 py-2.5"
          :class="[columnStyle[status].header, columnStyle[status].bar]"
        >
          <div class="flex items-center justify-between gap-2">
            <h2 class="text-sm font-semibold">
              {{ t(`KANBAN.CONVERSATION_KANBAN_${status.toUpperCase()}`) }}
            </h2>
            <span
              class="rounded-full px-2 py-0.5 text-xs font-semibold"
              :class="columnStyle[status].badge"
            >
              {{ displayedConversations(status).length }}
            </span>
          </div>
        </header>
        <Draggable
          :list="displayedConversations(status)"
          group="conversation-kanban"
          item-key="id"
          :disabled="isSearching"
          :delay="200"
          :delay-on-touch-only="true"
          class="flex min-h-24 flex-1 flex-col gap-2 overflow-y-auto p-2"
          @change="onListChange(status, $event)"
          @scroll="onColumnScroll(status, $event)"
        >
          <template #item="{ element: conversation }">
            <ConversationKanbanCard
              :conversation="conversation"
              :inbox="inboxById(conversation.inbox_id)"
              :account-labels="accountLabels"
              :selected="isConversationSelected(conversation.id)"
              :selection-mode="selectionMode"
              @open="onCardOpen"
              @long-press="onCardLongPress"
              @toggle-select="onToggleSelect"
            />
          </template>
        </Draggable>
        <div
          v-if="loadingMoreByStatus[status]"
          class="flex items-center justify-center gap-2 px-3 pb-3 text-xs text-slate-400 dark:text-slate-500"
        >
          <Spinner :size="14" />
          {{ t('KANBAN.CONVERSATION_KANBAN_LOADING_MORE') }}
        </div>
        <p
          v-if="displayedConversations(status).length === 0"
          class="px-3 pb-3 text-center text-sm text-slate-400 dark:text-slate-500"
        >
          {{ t('KANBAN.CONVERSATION_KANBAN_EMPTY') }}
        </p>
      </section>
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
