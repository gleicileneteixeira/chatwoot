<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Draggable from 'vuedraggable';
import DealCard from './DealCard.vue';
import { useStore } from 'vuex';
import { canDeleteDeals } from 'dashboard/helper/agentPermissions';

const props = defineProps({
  stages: {
    type: Array,
    default: () => [],
  },
  dealsByStage: {
    type: Function,
    required: true,
  },
  cardDisplay: {
    type: Object,
    default: () => ({}),
  },
  customFieldDefinitions: {
    type: Array,
    default: () => [],
  },
  // Totais por etapa calculados dos negócios já carregados (sem
  // filtro): dispensa recarregar os funis só para refrescar o
  // cabeçalho da coluna depois de cada ação.
  stageTotals: {
    type: Object,
    default: null,
  },
});

const emit = defineEmits([
  'move-deal',
  'select-deal',
  'open-tasks',
  'mark-as-won',
  'request-lost',
  'request-delete',
  'rename-stage',
  'delete-stage',
  'open-stage-automation',
  'toggle-stage-automation',
  'open-stage-bulk-message',
  'load-more-stage',
]);

const { t } = useI18n();
const store = useStore();
// Excluir negócio: só administradora ou liberação por atendente.
const showDeleteZone = computed(() =>
  canDeleteDeals(
    store.getters.getCurrentUser,
    store.getters.getCurrentAccountId
  )
);

const localDeals = ref({});
const wonZone = ref([]);
const lostZone = ref([]);
const deleteZone = ref([]);
const editingStageId = ref(null);
const editingStageName = ref('');

const syncLocalDeals = () => {
  props.stages.forEach(stage => {
    const next = props.dealsByStage(stage.id);
    const current = localDeals.value[stage.id];
    if (!current) {
      localDeals.value[stage.id] = [...next];
      return;
    }
    // Atualiza a lista no lugar, sem trocar o array: trocar o array durante
    // um arraste derruba o estado interno do Sortable e quebra o drop.
    const sameOrder =
      current.length === next.length &&
      current.every((deal, index) => deal.id === next[index].id);
    if (sameOrder) {
      next.forEach((deal, index) => {
        if (current[index] !== deal) current[index] = deal;
      });
      return;
    }
    current.splice(0, current.length, ...next);
  });
  Object.keys(localDeals.value).forEach(stageId => {
    if (!props.stages.some(stage => stage.id === Number(stageId))) {
      delete localDeals.value[stageId];
    }
  });
};

watch(
  () => props.stages.flatMap(stage => props.dealsByStage(stage.id)),
  syncLocalDeals,
  { immediate: true, deep: true }
);

const formattedTotal = amountInCents => {
  return new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format((amountInCents || 0) / 100);
};

// Barra de progresso da coluna, estilo Krayin: a parte do valor total do
// quadro que está nesta etapa. A largura vem do dado, então é :style
// (mesma exceção documentada das cores de etiqueta, que também vêm do
// dado e não existem como classe Tailwind).
const stageTotalDeals = stage =>
  props.stageTotals?.[stage.id]?.total ?? stage.total_deals ?? 0;
const stageTotalAmount = stage =>
  props.stageTotals?.[stage.id]?.amountInCents ??
  stage.total_amount_in_cents ??
  0;

const boardTotalAmount = computed(() =>
  props.stages.reduce((sum, stage) => sum + stageTotalAmount(stage), 0)
);

const stageProgress = stage => {
  if (!boardTotalAmount.value) return 0;
  return Math.round((stageTotalAmount(stage) / boardTotalAmount.value) * 100);
};

const positionForMove = (stageId, movedDealId) => {
  const list = localDeals.value[stageId] || [];
  const index = list.findIndex(deal => deal.id === movedDealId);
  const previous = list[index - 1];
  const next = list[index + 1];
  if (next) return next.position - 1;
  if (previous) return previous.position + 1;
  return 1;
};

const onListChange = (stageId, event) => {
  // O evento `end` do Sortable dispara na lista de origem, então ele sempre
  // mandava a coluna de onde o card saiu (e a posição 1). O `change` dispara
  // na lista de destino (added) ou na mesma lista (moved), com a etapa certa.
  const change = event.added || event.moved;
  if (!change) return;
  const movedDealId = change.element?.id;
  if (!movedDealId) return;
  if (event.added) {
    // Regra da fila: card que muda de coluna cai no FIM da fila da coluna
    // nova, sem passar na frente de quem já esperava. Só arrastar dentro
    // da mesma coluna (moved) muda a posição de propósito.
    const list = localDeals.value[stageId] || [];
    const index = list.findIndex(deal => deal.id === movedDealId);
    if (index > -1 && index < list.length - 1) {
      const [deal] = list.splice(index, 1);
      list.push(deal);
    }
  }
  // Mudou de coluna e ainda há cards não carregados nela: sem posição,
  // o servidor põe no fim real da fila (não no fim dos 15 visíveis).
  const totals = props.stageTotals?.[stageId];
  const hasUnloaded = totals && totals.loaded < totals.total;
  emit('move-deal', {
    id: movedDealId,
    stageId,
    position:
      event.added && hasUnloaded
        ? undefined
        : positionForMove(stageId, movedDealId),
  });
};

const dropZones = {
  won: wonZone,
  lost: lostZone,
  delete: deleteZone,
};

const onDropZoneAdd = (zoneName, event) => {
  const movedDealId = Number(event.item?.dataset?.dealId);
  const zoneList = dropZones[zoneName].value;
  zoneList.splice(0, zoneList.length);
  if (!movedDealId) return;
  if (zoneName === 'won') emit('mark-as-won', movedDealId);
  if (zoneName === 'lost') emit('request-lost', movedDealId);
  if (zoneName === 'delete') emit('request-delete', movedDealId);
};

// Rolar a coluna até perto do fim carrega os próximos 15 da etapa.
const onColumnScroll = (stage, event) => {
  const el = event.target;
  if (el.scrollTop + el.clientHeight < el.scrollHeight - 240) return;
  const totals = props.stageTotals?.[stage.id];
  if (totals && !totals.loading && totals.loaded < totals.total) {
    emit('load-more-stage', stage.id);
  }
};

const startRenameStage = stage => {
  editingStageId.value = stage.id;
  editingStageName.value = stage.name;
};

const confirmRenameStage = stage => {
  const name = editingStageName.value.trim();
  editingStageId.value = null;
  // Reseta o texto para o nome atual: sem isso, o blur que dispara quando o
  // campo some (após o Enter) mandaria o renomear de novo.
  editingStageName.value = stage.name;
  if (name && name !== stage.name) {
    emit('rename-stage', { id: stage.id, name });
  }
};
</script>

<template>
  <div class="flex flex-1 gap-4 overflow-x-auto pb-4">
    <div
      v-for="stage in stages"
      :key="stage.id"
      class="flex w-72 shrink-0 flex-col rounded-xl border border-slate-200 bg-white p-2 shadow-sm dark:border-slate-800 dark:bg-slate-900/80"
    >
      <div class="mb-2 px-1">
        <div class="flex items-center justify-between gap-2">
          <input
            v-if="editingStageId === stage.id"
            v-model="editingStageName"
            type="text"
            class="w-full rounded border border-slate-300 bg-white px-2 py-1 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            @blur="confirmRenameStage(stage)"
            @keyup.enter="confirmRenameStage(stage)"
          />
          <button
            v-else
            type="button"
            class="truncate text-left text-sm font-semibold text-slate-800 hover:underline dark:text-slate-100"
            @click="startRenameStage(stage)"
          >
            {{ stage.name }} ({{ stageTotalDeals(stage) }})
          </button>
          <div class="flex shrink-0 items-center gap-1">
            <button
              type="button"
              class="text-slate-400 hover:text-slate-600 dark:hover:text-slate-200"
              :title="t('KANBAN.BULK_MESSAGE')"
              @click="$emit('open-stage-bulk-message', stage)"
            >
              <span class="i-lucide-megaphone text-base" />
            </button>
            <button
              type="button"
              :title="t('KANBAN.AUTOMATION_TOGGLE_MOVE')"
              @click="$emit('toggle-stage-automation', stage)"
            >
              <span
                class="i-lucide-message-circle text-base"
                :class="
                  stage.stage_automation?.move_enabled
                    ? 'text-green-500'
                    : 'text-slate-300 dark:text-slate-600'
                "
              />
            </button>
            <button
              type="button"
              class="text-slate-400 hover:text-slate-600 dark:hover:text-slate-200"
              :title="t('KANBAN.STAGE_AUTOMATION')"
              @click="$emit('open-stage-automation', stage)"
            >
              <span class="i-lucide-settings text-base" />
            </button>
            <button
              type="button"
              class="text-slate-400 hover:text-red-500 dark:hover:text-red-400"
              :title="t('KANBAN.DELETE')"
              @click="$emit('delete-stage', stage)"
            >
              <span class="i-lucide-trash-2 text-base" />
            </button>
          </div>
        </div>
        <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
          {{ formattedTotal(stageTotalAmount(stage)) }}
        </p>
        <div
          class="mt-1.5 h-1 w-full overflow-hidden rounded-full bg-slate-200 dark:bg-slate-700"
        >
          <div
            class="h-full rounded-full bg-green-500"
            :style="{ width: `${stageProgress(stage)}%` }"
          />
        </div>
      </div>
      <Draggable
        v-model="localDeals[stage.id]"
        :data-stage-id="stage.id"
        group="kanban"
        item-key="id"
        tag="div"
        :delay="200"
        :delay-on-touch-only="true"
        class="flex min-h-24 flex-1 flex-col gap-2 overflow-y-auto"
        @change="onListChange(stage.id, $event)"
        @scroll="onColumnScroll(stage, $event)"
      >
        <template #item="{ element }">
          <div :data-deal-id="element.id" @click="$emit('select-deal', element)">
            <DealCard
              :deal="element"
              :card-display="cardDisplay"
              :custom-field-definitions="customFieldDefinitions"
              @open-tasks="$emit('open-tasks', $event)"
              @mark-as-won="$emit('mark-as-won', $event)"
              @request-lost="$emit('request-lost', $event)"
              @request-delete="$emit('request-delete', $event)"
            />
          </div>
        </template>
      </Draggable>
      <div
        v-if="stageTotals?.[stage.id]?.total > stageTotals[stage.id].loaded"
        class="flex flex-col items-center gap-1 px-1 py-2"
      >
        <span class="text-xs text-slate-400 dark:text-slate-500">
          {{
            t('KANBAN.BOARD_SHOWING', {
              loaded: stageTotals[stage.id].loaded,
              total: stageTotals[stage.id].total,
            })
          }}
        </span>
        <button
          type="button"
          :disabled="stageTotals[stage.id].loading"
          class="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700"
          @click="emit('load-more-stage', stage.id)"
        >
          {{ t('KANBAN.BOARD_LOAD_MORE') }}
        </button>
      </div>
      <p
        v-if="dealsByStage(stage.id).length === 0"
        class="px-1 py-2 text-center text-xs text-slate-400 dark:text-slate-500"
      >
        {{ t('KANBAN.NO_DEALS') }}
      </p>
    </div>
  </div>
  <div class="mt-2 flex flex-wrap gap-2">
    <Draggable
      v-model="wonZone"
      group="kanban"
      item-key="id"
      tag="div"
      class="flex min-h-10 flex-1 items-center justify-center rounded-lg border-2 border-dashed border-green-400 bg-green-50 px-3 py-2 text-sm font-medium text-green-700 dark:border-green-600 dark:bg-green-900/40 dark:text-green-300"
      @add="onDropZoneAdd('won', $event)"
    >
      <template #item>
        <span />
      </template>
      <template #footer>
        <span>{{ t('KANBAN.MARK_AS_WON') }}</span>
      </template>
    </Draggable>
    <Draggable
      v-model="lostZone"
      group="kanban"
      item-key="id"
      tag="div"
      class="flex min-h-10 flex-1 items-center justify-center rounded-lg border-2 border-dashed border-red-400 bg-red-50 px-3 py-2 text-sm font-medium text-red-700 dark:border-red-600 dark:bg-red-900/40 dark:text-red-300"
      @add="onDropZoneAdd('lost', $event)"
    >
      <template #item>
        <span />
      </template>
      <template #footer>
        <span>{{ t('KANBAN.MARK_AS_LOST') }}</span>
      </template>
    </Draggable>
    <Draggable
      v-if="showDeleteZone"
      v-model="deleteZone"
      group="kanban"
      item-key="id"
      tag="div"
      class="flex min-h-10 flex-1 items-center justify-center rounded-lg border-2 border-dashed border-slate-400 bg-slate-50 px-3 py-2 text-sm font-medium text-slate-700 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-300"
      @add="onDropZoneAdd('delete', $event)"
    >
      <template #item>
        <span />
      </template>
      <template #footer>
        <span>{{ t('KANBAN.DELETE_DEAL') }}</span>
      </template>
    </Draggable>
  </div>
</template>
