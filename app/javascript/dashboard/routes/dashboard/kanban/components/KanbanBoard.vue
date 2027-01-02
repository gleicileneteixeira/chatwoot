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
// Mesma cara bonitinha do quadro de Leads: coluna pastel com
// cabeçalho colorido e letra escura legível nos dois temas. As
// etapas do funil não têm cor própria salva, então a cor gira pela
// posição da coluna, na mesma paleta dos Leads.
const STAGE_COLOR_STYLES = [
  {
    column: 'bg-violet-50/70 dark:bg-[#0a1020]/70 border-violet-200 dark:border-white/10',
    header: 'border-violet-400 text-slate-900 dark:text-violet-200 uppercase tracking-wide',
    badge: 'bg-violet-500 text-white',
    hex: '#8b5cf6',
  },
  {
    column: 'bg-amber-50/70 dark:bg-[#0a1020]/70 border-amber-200 dark:border-white/10',
    header: 'border-amber-400 text-slate-900 dark:text-amber-200 uppercase tracking-wide',
    badge: 'bg-amber-700 text-white',
    hex: '#f59e0b',
  },
  {
    column: 'bg-blue-50/70 dark:bg-[#0a1020]/70 border-blue-200 dark:border-white/10',
    header: 'border-blue-400 text-slate-900 dark:text-blue-200 uppercase tracking-wide',
    badge: 'bg-blue-700 text-white',
    hex: '#3b82f6',
  },
  {
    column: 'bg-green-50/70 dark:bg-[#0a1020]/70 border-green-200 dark:border-white/10',
    header: 'border-green-400 text-slate-900 dark:text-green-200 uppercase tracking-wide',
    badge: 'bg-green-600 text-white',
    hex: '#22c55e',
  },
  {
    column: 'bg-rose-50/70 dark:bg-[#0a1020]/70 border-rose-200 dark:border-white/10',
    header: 'border-rose-400 text-slate-900 dark:text-rose-200 uppercase tracking-wide',
    badge: 'bg-rose-700 text-white',
    hex: '#f43f5e',
  },
  {
    column: 'bg-teal-50/70 dark:bg-[#0a1020]/70 border-teal-200 dark:border-white/10',
    header: 'border-teal-400 text-slate-900 dark:text-teal-200 uppercase tracking-wide',
    badge: 'bg-teal-700 text-white',
    hex: '#14b8a6',
  },
  {
    column: 'bg-pink-50/70 dark:bg-[#0a1020]/70 border-pink-200 dark:border-white/10',
    header: 'border-pink-400 text-slate-900 dark:text-pink-200 uppercase tracking-wide',
    badge: 'bg-pink-700 text-white',
    hex: '#ec4899',
  },
  {
    column: 'bg-indigo-50/70 dark:bg-[#0a1020]/70 border-indigo-200 dark:border-white/10',
    header: 'border-indigo-400 text-slate-900 dark:text-indigo-200 uppercase tracking-wide',
    badge: 'bg-indigo-600 text-white',
    hex: '#6366f1',
  },
];
const stageStyle = index =>
  STAGE_COLOR_STYLES[index % STAGE_COLOR_STYLES.length];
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
    <section
      v-for="(stage, stageIndex) in stages"
      :key="stage.id"
      class="atto-kanban-column flex w-[85vw] max-w-80 shrink-0 flex-col rounded-2xl border p-1"
      :class="stageStyle(stageIndex).column"
    >
      <header
        class="border-t-4 px-2.5 py-2.5"
        :class="stageStyle(stageIndex).header"
      >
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
            class="atto-kanban-stage-title min-w-0 truncate text-left hover:underline"
            @click="startRenameStage(stage)"
          >
            {{ stage.name }}
          </button>
          <span
            class="atto-kanban-count shrink-0 rounded-full px-2 py-0.5 text-xs font-semibold"
            :class="stageStyle(stageIndex).badge"
          >
            {{ stageTotalDeals(stage) }}
          </span>
          <div class="flex shrink-0 items-center gap-1">
            <button
              type="button"
              class="atto-kanban-stage-action flex size-7 items-center justify-center rounded-md"
              :title="t('KANBAN.BULK_MESSAGE')"
              @click="$emit('open-stage-bulk-message', stage)"
            >
              <span class="i-lucide-megaphone text-base" />
            </button>
            <button
              type="button"
              class="atto-kanban-stage-action flex size-7 items-center justify-center rounded-md"
              :title="t('KANBAN.AUTOMATION_TOGGLE_MOVE')"
              @click="$emit('toggle-stage-automation', stage)"
            >
              <span
                class="i-lucide-message-circle text-base"
                :class="
                  stage.stage_automation?.move_enabled
                    ? 'text-green-700 dark:text-green-300'
                    : 'text-slate-600'
                "
              />
            </button>
            <button
              type="button"
              class="atto-kanban-stage-action flex size-7 items-center justify-center rounded-md"
              :title="t('KANBAN.STAGE_AUTOMATION')"
              @click="$emit('open-stage-automation', stage)"
            >
              <span class="i-lucide-settings text-base" />
            </button>
            <button
              type="button"
              class="atto-kanban-stage-action flex size-7 items-center justify-center rounded-md hover:text-red-500"
              :title="t('KANBAN.DELETE')"
              @click="$emit('delete-stage', stage)"
            >
              <span class="i-lucide-trash-2 text-base" />
            </button>
          </div>
        </div>
      </header>
      <Draggable
        v-model="localDeals[stage.id]"
        :data-stage-id="stage.id"
        group="kanban"
        item-key="id"
        tag="div"
        :delay="200"
        :delay-on-touch-only="true"
        class="flex min-h-24 flex-1 flex-col gap-2 overflow-y-auto p-2"
        @change="onListChange(stage.id, $event)"
        @scroll="onColumnScroll(stage, $event)"
      >
        <template #item="{ element }">
          <div :data-deal-id="element.id" @click="$emit('select-deal', element)">
            <DealCard
              :stage-color="stageStyle(stageIndex).hex"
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
        <span class="text-xs text-n-slate-11">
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
        class="atto-kanban-empty px-3 pb-3 text-center text-sm"
      >
        {{ t('KANBAN.NO_DEALS') }}
      </p>
      <footer class="atto-kanban-stage-total mx-2 mb-2 mt-auto pt-2">
        <p class="atto-kanban-stage-total-label text-xs font-semibold">
          {{ t('KANBAN.TOTAL') }}
        </p>
        <p class="atto-kanban-stage-total-value text-sm font-extrabold">
          {{ formattedTotal(stageTotalAmount(stage)) }}
        </p>
        <div class="atto-kanban-stage-progress mt-1.5 h-1 w-full overflow-hidden rounded-full">
          <div
            class="h-full rounded-full bg-green-500"
            :style="{ width: `${stageProgress(stage)}%` }"
          />
        </div>
      </footer>
    </section>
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

<style scoped>
/* atto-kanban-site-v46: cara do site nos dois kanbans, CSS proprio
   sem depender de dark:/arbitrario do Tailwind. Cor da etapa so na
   barrinha do card, pilula de contagem e titulo. */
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
.atto-kanban-stage-total {
  border-top: 1px dashed rgba(217, 119, 6, 0.55);
}
.atto-kanban-stage-total-label {
  color: #b45309;
}
.atto-kanban-stage-total-value {
  color: #0f172a;
}
.atto-kanban-stage-progress {
  background-color: rgba(100, 116, 139, 0.25);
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
:global(.dark) .atto-kanban-stage-total {
  border-top-color: rgba(251, 191, 36, 0.45);
}
:global(.dark) .atto-kanban-stage-total-label {
  color: #fde68a;
}
:global(.dark) .atto-kanban-stage-total-value {
  color: #ffffff;
}
:global(.dark) .atto-kanban-stage-progress {
  background-color: rgba(255, 255, 255, 0.15);
}
</style>
