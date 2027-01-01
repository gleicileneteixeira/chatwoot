<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import DealModal from '../kanban/components/DealModal.vue';
import { canDeleteDeals } from 'dashboard/helper/agentPermissions';

const props = defineProps({
  conversationId: {
    type: [Number, String],
    required: true,
  },
  contactId: {
    type: [Number, String],
    default: null,
  },
});

const { t } = useI18n();
const store = useStore();
const router = useRouter();

const isLoading = ref(false);
const confirmDialogRef = ref(null);
const dealToDelete = ref(null);

const deals = computed(() => store.getters['kanban/getContactDeals']);
// Excluir negócio: só administradora ou liberação por atendente.
const showDeleteDeal = computed(() =>
  canDeleteDeals(
    store.getters.getCurrentUser,
    store.getters.getCurrentAccountId
  )
);

// Criar sem sair da conversa: o modal abre aqui mesmo, no primeiro
// funil (o mesmo padrão da página do Kanban).
const pipelines = computed(() => store.getters['kanban/getPipelines']);
const createPipeline = computed(() => pipelines.value[0] || null);
const createStages = computed(() =>
  createPipeline.value
    ? store.getters['kanban/getStages'](createPipeline.value.id)
    : []
);
const createCustomFieldDefinitions = computed(() =>
  createPipeline.value
    ? store.getters['kanban/getCustomFieldDefinitions'](
        createPipeline.value.id
      )
    : []
);
const showCreateModal = ref(false);
const canCreate = computed(() => !!createPipeline.value);

const stagesFor = pipelineId =>
  store.getters['kanban/getStages'](pipelineId);

// Na barra lateral só aparecem negócios abertos/em andamento.
// Ganhos e perdidos não somem do sistema: continuam no Kanban e
// aqui viram só uma linha de contagem, para o painel não ficar
// extenso com o histórico do contato.
// Todos os abertos simplificados sempre (linha menor por negócio),
// com opção de expansão: clicar na linha abre o card completo, com
// tudo funcionando. Passando de 5 linhas, mostra 5 + botão Mais
// para o painel não virar uma rolagem sem fim.
const openDeals = computed(() =>
  deals.value.filter(deal => deal.status !== 'won' && deal.status !== 'lost')
);
const wonDealsTotal = computed(
  () => deals.value.filter(deal => deal.status === 'won').length
);
const lostDealsTotal = computed(
  () => deals.value.filter(deal => deal.status === 'lost').length
);
const hasClosedDeals = computed(
  () => wonDealsTotal.value + lostDealsTotal.value > 0
);
const VISIBLE_DEALS_LIMIT = 5;
const hasHiddenDeals = computed(
  () => openDeals.value.length > VISIBLE_DEALS_LIMIT
);
const showAllDeals = ref(false);
const expandedDealId = ref(null);
const visibleDeals = computed(() =>
  hasHiddenDeals.value && !showAllDeals.value
    ? openDeals.value.slice(0, VISIBLE_DEALS_LIMIT)
    : openDeals.value
);
const hiddenDealsCount = computed(
  () => openDeals.value.length - VISIBLE_DEALS_LIMIT
);
const isDealExpanded = deal => expandedDealId.value === deal.id;
const toggleDealExpanded = deal => {
  expandedDealId.value = expandedDealId.value === deal.id ? null : deal.id;
};
const stageName = deal =>
  stagesFor(deal.pipeline_id).find(stage => stage.id === deal.stage_id)
    ?.name || '';

const loadDeals = async () => {
  if (!props.contactId) return;
  // Só mostra "Carregando" sem nada na tela; trocar de contato mantém
  // a lista visível até os negócios novos chegarem.
  isLoading.value = deals.value.length === 0;
  try {
    // Funis só na primeira vez da sessão (as mutações mantêm nomes de
    // etapa atualizados) e em paralelo com os negócios do contato:
    // abrir conversa não pode custar dois pedidos pesados em fila.
    const loads = [store.dispatch('kanban/getContactDeals', props.contactId)];
    if (pipelines.value.length === 0) {
      loads.push(store.dispatch('kanban/getPipelines'));
    }
    await Promise.all(loads);
  } finally {
    isLoading.value = false;
  }
};

const formatAmount = cents =>
  new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format((cents || 0) / 100);

// LTV do contato: soma dos negócios ganhos dele (todos os funis, pois
// a lista aqui já traz todos os negócios do contato).
const lifetimeValue = computed(() =>
  deals.value
    .filter(deal => deal.status === 'won')
    .reduce((total, deal) => total + (deal.amount_in_cents || 0), 0)
);

const statusLabel = deal => {
  if (deal.status === 'won') return t('KANBAN.STATUS_WON');
  if (deal.status === 'lost') return t('KANBAN.STATUS_LOST');
  return t('KANBAN.STATUS_OPEN');
};

const statusBadgeClass = deal => {
  if (deal.status === 'won') return 'bg-green-100 text-green-800';
  if (deal.status === 'lost') return 'bg-red-100 text-red-800';
  return 'bg-slate-100 text-slate-700';
};

const onMoveStage = async (deal, stageId) => {
  try {
    await store.dispatch('kanban/moveDeal', {
      id: deal.id,
      stageId: Number(stageId),
      position: deal.position,
    });
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const onMarkAsWon = async deal => {
  try {
    await store.dispatch('kanban/markDealAsWon', deal.id);
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const onMarkAsLost = async deal => {
  try {
    await store.dispatch('kanban/markDealAsLost', {
      id: deal.id,
      lostReason: '',
    });
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const onRequestDelete = deal => {
  dealToDelete.value = deal;
  confirmDialogRef.value?.open?.();
};

const onConfirmDialog = async () => {
  const deal = dealToDelete.value;
  dealToDelete.value = null;
  if (!deal) return;
  try {
    await store.dispatch('kanban/deleteDeal', deal.id);
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const onCreateDeal = () => {
  if (!canCreate.value) return;
  showCreateModal.value = true;
};

const onDealCreated = () => {
  showCreateModal.value = false;
};

const onOpenKanban = () => {
  router.push({ name: 'kanban_dashboard' });
};

watch(
  () => props.contactId,
  () => {
    showAllDeals.value = false;
    expandedDealId.value = null;
    loadDeals();
  }
);

onMounted(loadDeals);
</script>

<template>
  <div class="flex flex-col gap-3 px-1 py-2">
    <div class="flex flex-wrap gap-2">
      <button
        type="button"
        :disabled="!canCreate"
        class="rounded-md bg-woot-500 px-2.5 py-1.5 text-xs font-medium text-white hover:bg-woot-600 disabled:opacity-50"
        @click="onCreateDeal"
      >
        {{ $t('KANBAN.CREATE_FROM_CONVERSATION') }}
      </button>
      <button
        type="button"
        class="rounded-md border border-n-weak px-2.5 py-1.5 text-xs font-medium text-n-slate-12 hover:bg-n-solid-2"
        @click="onOpenKanban"
      >
        {{ $t('KANBAN.VIEW_KANBAN') }}
      </button>
    </div>
    <div v-if="isLoading" class="text-sm text-slate-500">
      {{ $t('KANBAN.LOADING') }}
    </div>
    <template v-else-if="deals.length">
      <p
        v-if="wonDealsTotal > 0"
        class="text-sm text-n-slate-11"
      >
        {{ $t('KANBAN.LTV') }}:
        <span class="font-semibold text-n-slate-12">
          {{ formatAmount(lifetimeValue) }}
        </span>
        ·
        {{ $t('KANBAN.LTV_WON_DEALS', { count: wonDealsTotal }) }}
      </p>
      <template v-for="deal in visibleDeals" :key="deal.id">
        <button
          v-if="!isDealExpanded(deal)"
          type="button"
          class="flex w-full items-center justify-between gap-2 rounded-lg border border-n-weak bg-n-solid-1 px-3 py-2 text-left hover:bg-n-solid-2"
          @click="toggleDealExpanded(deal)"
        >
          <span class="flex min-w-0 flex-col">
            <span class="truncate text-sm font-medium text-n-slate-12">
              {{ deal.name }}
            </span>
            <span class="truncate text-xs text-n-slate-11">
              {{ formatAmount(deal.amount_in_cents) }}
              <template v-if="stageName(deal)">
                · {{ stageName(deal) }}
              </template>
            </span>
          </span>
          <span class="flex shrink-0 items-center gap-1.5">
            <span
              class="rounded-full px-2 py-0.5 text-xs font-medium"
              :class="statusBadgeClass(deal)"
            >
              {{ statusLabel(deal) }}
            </span>
            <span class="i-lucide-chevron-down text-base text-n-slate-11" />
          </span>
        </button>
        <div
          v-else
          class="flex flex-col gap-2 rounded-lg border border-n-weak bg-n-solid-1 p-3"
        >
          <div class="flex items-start justify-between gap-2">
            <span class="text-sm font-medium text-n-slate-12">
              {{ deal.name }}
            </span>
            <span class="flex shrink-0 items-center gap-1.5">
              <span
                class="rounded-full px-2 py-0.5 text-xs font-medium"
                :class="statusBadgeClass(deal)"
              >
                {{ statusLabel(deal) }}
              </span>
              <button
                type="button"
                class="flex h-6 w-6 items-center justify-center rounded-md text-n-slate-11 hover:bg-n-solid-2"
                :title="$t('KANBAN.SEE_LESS')"
                :aria-label="$t('KANBAN.SEE_LESS')"
                @click="toggleDealExpanded(deal)"
              >
                <span class="i-lucide-chevron-up text-base" />
              </button>
            </span>
          </div>
          <span class="text-sm font-semibold text-n-slate-12">
            {{ formatAmount(deal.amount_in_cents) }}
          </span>
          <label class="flex flex-col gap-1">
            <span class="text-xs text-n-slate-11">
              {{ $t('KANBAN.STAGE') }}
            </span>
            <select
              :value="deal.stage_id"
              :disabled="deal.status !== 'open'"
              class="w-full rounded-md border border-n-weak bg-n-solid-2 px-2 py-1.5 text-sm text-n-slate-12"
              @change="onMoveStage(deal, $event.target.value)"
            >
              <option
                v-for="stage in stagesFor(deal.pipeline_id)"
                :key="stage.id"
                :value="stage.id"
              >
                {{ stage.name }}
              </option>
            </select>
          </label>
          <div v-if="deal.status === 'open'" class="flex gap-1.5">
            <button
              type="button"
              class="flex h-8 w-8 items-center justify-center rounded-md bg-green-600 text-white hover:bg-green-700"
              :title="$t('KANBAN.MARK_AS_WON')"
              :aria-label="$t('KANBAN.MARK_AS_WON')"
              @click="onMarkAsWon(deal)"
            >
              <span class="i-lucide-check text-base" />
            </button>
            <button
              type="button"
              class="flex h-8 w-8 items-center justify-center rounded-md bg-red-600 text-white hover:bg-red-700"
              :title="$t('KANBAN.MARK_AS_LOST')"
              :aria-label="$t('KANBAN.MARK_AS_LOST')"
              @click="onMarkAsLost(deal)"
            >
              <span class="i-lucide-circle-x text-base" />
            </button>
            <button
              v-if="showDeleteDeal"
              type="button"
              class="flex h-8 w-8 items-center justify-center rounded-md border border-n-weak text-n-slate-12 hover:bg-n-solid-2"
              :title="$t('KANBAN.DELETE')"
              :aria-label="$t('KANBAN.DELETE')"
              @click="onRequestDelete(deal)"
            >
              <span class="i-lucide-trash-2 text-base" />
            </button>
          </div>
          <div v-else class="flex gap-1.5">
            <button
              v-if="showDeleteDeal"
              type="button"
              class="flex h-8 w-8 items-center justify-center rounded-md border border-n-weak text-n-slate-12 hover:bg-n-solid-2"
              :title="$t('KANBAN.DELETE')"
              :aria-label="$t('KANBAN.DELETE')"
              @click="onRequestDelete(deal)"
            >
              <span class="i-lucide-trash-2 text-base" />
            </button>
          </div>
        </div>
      </template>
      <button
        v-if="hasHiddenDeals"
        type="button"
        class="w-full rounded-md border border-n-weak px-2.5 py-1.5 text-xs font-medium text-n-slate-12 hover:bg-n-solid-2"
        @click="showAllDeals = !showAllDeals"
      >
        {{
          showAllDeals
            ? $t('KANBAN.SEE_LESS')
            : `${$t('KANBAN.SEE_MORE')} (${hiddenDealsCount})`
        }}
      </button>
      <button
        v-if="hasClosedDeals"
        type="button"
        class="w-full rounded-md px-2.5 py-1 text-left text-xs text-n-slate-11 hover:bg-n-solid-2"
        @click="onOpenKanban"
      >
        {{ wonDealsTotal }} {{ $t('KANBAN.STATUS_WON') }} ·
        {{ lostDealsTotal }} {{ $t('KANBAN.STATUS_LOST') }} ·
        {{ $t('KANBAN.VIEW_KANBAN') }}
      </button>
    </template>
    <div v-else class="flex flex-col items-start gap-2">
      <p class="text-sm text-n-slate-11">
        {{ $t('KANBAN.NO_DEALS_FOR_CONTACT') }}
      </p>
    </div>
    <Dialog
      ref="confirmDialogRef"
      type="alert"
      :title="$t('KANBAN.DELETE_DEAL')"
      :description="$t('KANBAN.DELETE_DEAL_CONFIRM')"
      :confirm-button-label="$t('KANBAN.DELETE')"
      @confirm="onConfirmDialog"
    />
    <DealModal
      v-if="showCreateModal && createPipeline"
      :stages="createStages"
      :pipeline-id="createPipeline.id"
      :pipeline-source="createPipeline.source"
      :custom-field-definitions="createCustomFieldDefinitions"
      :prefilled-contact-id="contactId"
      :prefilled-conversation-id="conversationId"
      @close="showCreateModal = false"
      @saved="onDealCreated"
    />
  </div>
</template>
