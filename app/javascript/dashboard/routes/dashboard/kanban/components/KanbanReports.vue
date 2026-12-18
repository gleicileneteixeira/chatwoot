<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import DealsAPI from 'dashboard/api/deals';

const props = defineProps({
  deals: {
    type: Array,
    default: () => [],
  },
  stages: {
    type: Array,
    default: () => [],
  },
  pipelineId: {
    type: Number,
    default: null,
  },
});

const { t } = useI18n();
const store = useStore();

// LTV: soma dos negócios ganhos por contato, em toda a conta (não só
// neste funil). Carrega uma vez ao abrir os relatórios.
const customerLtv = computed(() => store.getters['kanban/getCustomerLtv']);

onMounted(() => {
  if (!customerLtv.value?.length) {
    store.dispatch('kanban/getCustomerLtv');
  }
});

// Métricas de conversão agregadas no servidor (Kanban::DealMetrics):
// uma busca ao abrir e outra só quando troca o período ou o funil.
const PERIODS = [7, 30, 90];
const periodDays = ref(30);
const metrics = ref(null);
const metricsLoading = ref(false);
const metricsError = ref(false);
let fetchToken = 0;

const fetchMetrics = async () => {
  fetchToken += 1;
  const token = fetchToken;
  metricsLoading.value = true;
  metricsError.value = false;
  try {
    const response = await DealsAPI.getMetrics(
      props.pipelineId,
      periodDays.value
    );
    if (token !== fetchToken) return;
    metrics.value = response.data;
  } catch {
    if (token !== fetchToken) return;
    metricsError.value = true;
  } finally {
    if (token === fetchToken) metricsLoading.value = false;
  }
};

onMounted(fetchMetrics);
watch([periodDays, () => props.pipelineId], fetchMetrics);

const formatBRL = value =>
  new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format(value || 0);

const formatCents = cents => formatBRL((cents || 0) / 100);

const formatPercent = value =>
  value === null || value === undefined
    ? '—'
    : `${Number(value).toLocaleString('pt-BR', { maximumFractionDigits: 1 })}%`;

const formatDuration = seconds => {
  if (seconds === null || seconds === undefined) return '—';
  if (seconds < 60) return t('KANBAN.REPORTS_DURATION_UNDER_MIN');
  if (seconds < 3600) {
    return t('KANBAN.REPORTS_DURATION_MIN', {
      value: Math.round(seconds / 60),
    });
  }
  if (seconds < 86400) {
    return t('KANBAN.REPORTS_DURATION_HOUR', {
      hours: Math.floor(seconds / 3600),
      minutes: String(Math.floor((seconds % 3600) / 60)).padStart(2, '0'),
    });
  }
  return t('KANBAN.REPORTS_DURATION_DAY', {
    days: Math.floor(seconds / 86400),
    hours: Math.floor((seconds % 86400) / 3600),
  });
};

// Comparação com o período anterior: ▲/▼ e a variação. Em tempo de
// resposta, cair é bom (invert). Conversão compara em pontos
// percentuais (points), não em % sobre %.
const deltaFor = (
  current,
  previous,
  { invert = false, points = false } = {}
) => {
  if (current === null || current === undefined) return null;
  if (!previous) {
    return current > 0
      ? { text: `▲ ${t('KANBAN.REPORTS_DELTA_NEW')}`, good: !invert }
      : null;
  }
  const diff = points
    ? current - previous
    : ((current - previous) / previous) * 100;
  if (!diff) return null;
  const arrow = diff > 0 ? '▲' : '▼';
  const amount = Math.abs(diff).toLocaleString('pt-BR', {
    maximumFractionDigits: 1,
  });
  return {
    text: points
      ? `${arrow} ${t('KANBAN.REPORTS_DELTA_PP', { value: amount })}`
      : `${arrow} ${amount}%`,
    good: invert ? diff < 0 : diff > 0,
  };
};

const cards = computed(() => {
  if (!metrics.value) return [];
  const { current, previous, first_response: firstResponse } = metrics.value;
  return [
    {
      key: 'won-value',
      label: t('KANBAN.REPORTS_WON_VALUE'),
      help: t('KANBAN.REPORTS_WON_VALUE_HELP'),
      value: formatCents(current.won_value_cents),
      sub: `${current.won_count} ${t('KANBAN.REPORTS_WON')}`,
      delta: deltaFor(current.won_value_cents, previous.won_value_cents),
    },
    {
      key: 'conversion',
      label: t('KANBAN.REPORTS_WON_LOST_PERIOD'),
      help: t('KANBAN.REPORTS_CONVERSION_HELP'),
      value: formatPercent(current.conversion_rate),
      sub:
        `${current.won_count} ${t('KANBAN.REPORTS_WON')} · ` +
        `${current.lost_count} ${t('KANBAN.REPORTS_LOST')}`,
      delta: deltaFor(current.conversion_rate, previous.conversion_rate, {
        points: true,
      }),
    },
    {
      key: 'first-response',
      label: t('KANBAN.REPORTS_FIRST_RESPONSE'),
      help: t('KANBAN.REPORTS_FIRST_RESPONSE_HELP'),
      value: formatDuration(firstResponse.avg_seconds),
      sub: firstResponse.count
        ? t('KANBAN.REPORTS_FIRST_RESPONSE_MEDIAN', {
            value: formatDuration(firstResponse.median_seconds),
            count: firstResponse.count,
          })
        : t('KANBAN.REPORTS_FIRST_RESPONSE_NONE'),
      delta: deltaFor(
        firstResponse.avg_seconds,
        firstResponse.previous_avg_seconds,
        { invert: true }
      ),
    },
    {
      key: 'open',
      label: t('KANBAN.REPORTS_OPEN_NOW'),
      help: t('KANBAN.REPORTS_OPEN_HELP'),
      value: formatCents(current.open_value_cents),
      sub: `${current.open_count} ${t('KANBAN.DEALS')}`,
      delta: null,
    },
  ];
});

const funnel = computed(() => metrics.value?.funnel || []);
const cohort = computed(() => metrics.value?.cohort || null);
const ranking = computed(() => metrics.value?.ranking || []);

// Largura da barra em % do maior valor; mínimo de 3% para aparecer.
const barWidth = (value, max) => {
  if (!value || !max) return 0;
  return Math.max(3, (value / max) * 100);
};

const lossReasons = computed(() => {
  const rows = (metrics.value?.loss_reasons || []).map(row => ({
    label: row.reason || t('KANBAN.REPORTS_NO_REASON'),
    count: row.count,
  }));
  const max = Math.max(0, ...rows.map(row => row.count));
  return rows.map(row => ({ ...row, width: barWidth(row.count, max) }));
});

// Valor aberto por etapa e ganhos/perdidos por mês vêm agregados do
// servidor (métricas): o quadro carrega 15 por etapa, contar dos
// cards carregados subcontaria.
const valueByStage = computed(() => {
  const rows = (metrics.value?.value_by_stage || []).map(row => ({
    id: row.stage_id,
    name: row.name,
    count: row.count,
    value: (row.value_cents || 0) / 100,
  }));
  const max = Math.max(0, ...rows.map(row => row.value));
  return rows.map(row => ({ ...row, width: barWidth(row.value, max) }));
});

const monthKey = value => {
  if (!value) return '';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}`;
};

const lastSixMonths = computed(() => {
  const keys = [];
  const now = new Date();
  for (let i = 5; i >= 0; i -= 1) {
    const date = new Date(now.getFullYear(), now.getMonth() - i, 1);
    keys.push(
      `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}`
    );
  }
  return keys;
});

const monthly = computed(() => {
  const byKey = {};
  (metrics.value?.monthly_decided || []).forEach(row => {
    byKey[row.key] = row;
  });
  const rows = lastSixMonths.value.map(key => {
    const row = byKey[key] || {};
    return {
      key,
      label: new Date(`${key}-01T00:00:00`).toLocaleDateString('pt-BR', {
        month: 'short',
        year: '2-digit',
      }),
      wonValue: (row.won_value_cents || 0) / 100,
      lostValue: (row.lost_value_cents || 0) / 100,
      wonCount: row.won_count || 0,
      lostCount: row.lost_count || 0,
    };
  });
  const max = Math.max(
    0,
    ...rows.flatMap(row => [row.wonValue, row.lostValue])
  );
  return rows.map(row => ({
    ...row,
    wonHeight: barWidth(row.wonValue, max),
    lostHeight: barWidth(row.lostValue, max),
  }));
});

// Mesma paleta pastel colorida dos Leads/Kanban (referência Kommo
// que ela mandou): nada de gráfico cinza ou azul único.
const CHART_COLORS = [
  { bar: 'bg-violet-500', soft: 'bg-violet-100 dark:bg-violet-950/40 border-violet-300 dark:border-violet-800', text: 'text-violet-700 dark:text-violet-300' },
  { bar: 'bg-amber-500', soft: 'bg-amber-100 dark:bg-amber-950/40 border-amber-300 dark:border-amber-800', text: 'text-amber-700 dark:text-amber-300' },
  { bar: 'bg-blue-500', soft: 'bg-blue-100 dark:bg-blue-950/40 border-blue-300 dark:border-blue-800', text: 'text-blue-700 dark:text-blue-300' },
  { bar: 'bg-green-600', soft: 'bg-green-100 dark:bg-green-950/40 border-green-300 dark:border-green-800', text: 'text-green-700 dark:text-green-300' },
  { bar: 'bg-rose-500', soft: 'bg-rose-100 dark:bg-rose-950/40 border-rose-300 dark:border-rose-800', text: 'text-rose-700 dark:text-rose-300' },
  { bar: 'bg-teal-600', soft: 'bg-teal-100 dark:bg-teal-950/40 border-teal-300 dark:border-teal-800', text: 'text-teal-700 dark:text-teal-300' },
  { bar: 'bg-pink-500', soft: 'bg-pink-100 dark:bg-pink-950/40 border-pink-300 dark:border-pink-800', text: 'text-pink-700 dark:text-pink-300' },
  { bar: 'bg-indigo-500', soft: 'bg-indigo-100 dark:bg-indigo-950/40 border-indigo-300 dark:border-indigo-800', text: 'text-indigo-700 dark:text-indigo-300' },
];
const chartColor = index => CHART_COLORS[index % CHART_COLORS.length];

// Meta de valor ganho no período, definida por ela (sem número
// inventado): guardada neste navegador por funil; progresso usa o
// valor ganho real que o servidor já agregou para o período.
const goalKey = computed(() => `atto-kanban-goal-${props.pipelineId || 'all'}`);
const goalValue = ref(0);
const goalInput = ref('');
const loadGoal = () => {
  try {
    goalValue.value = Number(localStorage.getItem(goalKey.value)) || 0;
  } catch { goalValue.value = 0; }
  goalInput.value = goalValue.value ? String(goalValue.value) : '';
};
onMounted(loadGoal);
watch(goalKey, loadGoal);
const saveGoal = () => {
  const parsed = Number(String(goalInput.value).replace(',', '.'));
  goalValue.value = Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
  try {
    if (goalValue.value) localStorage.setItem(goalKey.value, String(goalValue.value));
    else localStorage.removeItem(goalKey.value);
  } catch { /* navegador sem armazenamento: meta vale nesta tela */ }
};
const goalProgress = computed(() => {
  const won = (metrics.value?.current?.won_value_cents || 0) / 100;
  if (!goalValue.value) return { won, percent: 0, remaining: 0 };
  return {
    won,
    percent: Math.min(100, (won / goalValue.value) * 100),
    remaining: Math.max(0, goalValue.value - won),
  };
});
</script>

<template>
  <div class="flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto pb-4 sm:gap-6">
    <div class="flex flex-wrap items-center gap-2">
      <span class="text-sm font-medium text-slate-600 dark:text-slate-300">
        {{ t('KANBAN.REPORTS_PERIOD_LABEL') }}
      </span>
      <button
        v-for="days in PERIODS"
        :key="days"
        type="button"
        class="rounded-full border px-3 py-1 text-sm font-medium"
        :class="
          periodDays === days
            ? 'border-woot-500 bg-woot-500 text-white'
            : 'border-slate-300 bg-white text-slate-700 hover:border-woot-400 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200'
        "
        :aria-pressed="periodDays === days"
        @click="periodDays = days"
      >
        {{ t(`KANBAN.REPORTS_PERIOD_${days}`) }}
      </button>
      <span
        v-if="metricsLoading"
        class="text-sm text-slate-500 dark:text-slate-400"
      >
        {{ t('KANBAN.REPORTS_LOADING') }}
      </span>
    </div>

    <div
      v-if="metricsError"
      class="flex flex-wrap items-center gap-3 rounded-lg border border-rose-300 bg-rose-50 p-4 text-sm text-rose-800 dark:border-rose-700 dark:bg-rose-950 dark:text-rose-200"
    >
      <span>{{ t('KANBAN.REPORTS_ERROR') }}</span>
      <button
        type="button"
        class="rounded-lg bg-rose-600 px-3 py-1 font-medium text-white hover:bg-rose-700"
        @click="fetchMetrics"
      >
        {{ t('KANBAN.REPORTS_RETRY') }}
      </button>
    </div>

    <template v-if="metrics">
      <div class="grid grid-cols-1 gap-3 min-[420px]:grid-cols-2 lg:grid-cols-4">
        <div
          v-for="(card, cardIndex) in cards"
          :key="card.key"
          class="min-w-0 rounded-lg border p-4"
          :class="chartColor(cardIndex).soft"
        >
          <p class="text-base font-semibold" :class="chartColor(cardIndex).text">
            {{ card.label }}
          </p>
          <p
            class="mt-1 truncate text-4xl font-bold tabular-nums text-slate-900 dark:text-white"
            :title="card.value"
          >
            {{ card.value }}
          </p>
          <p class="mt-1 text-sm text-slate-600 dark:text-slate-300">
            {{ card.help }}
          </p>
          <p class="mt-1 text-sm font-medium text-slate-700 dark:text-slate-200">
            {{ card.sub }}
          </p>
          <p
            v-if="card.delta"
            class="mt-1 text-sm font-medium"
            :class="
              card.delta.good
                ? 'text-green-700 dark:text-green-300'
                : 'text-rose-700 dark:text-rose-300'
            "
          >
            {{ card.delta.text }}
            <span class="font-normal text-slate-500 dark:text-slate-400">
              {{ t('KANBAN.REPORTS_VS_PREVIOUS') }}
            </span>
          </p>
        </div>
      </div>


      <section class="rounded-lg border border-green-300 bg-green-50 p-4 dark:border-green-800 dark:bg-green-950/30">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h3 class="text-lg font-semibold text-green-900 dark:text-green-100">{{ t('KANBAN.REPORTS_GOAL') }}</h3>
            <p class="text-sm text-green-800 dark:text-green-200">{{ t('KANBAN.REPORTS_GOAL_HELP') }}</p>
          </div>
          <form class="flex items-center gap-2" @submit.prevent="saveGoal">
            <label class="text-sm text-green-800 dark:text-green-200" for="kanban-goal-input">{{ t('KANBAN.REPORTS_GOAL_VALUE') }}</label>
            <input id="kanban-goal-input" v-model="goalInput" inputmode="decimal" class="w-32 rounded-lg border border-green-300 bg-white px-2 py-1 text-sm text-slate-900 dark:border-green-700 dark:bg-slate-800 dark:text-white" :placeholder="t('KANBAN.REPORTS_GOAL_PLACEHOLDER')" />
            <button type="submit" class="rounded-lg bg-green-600 px-3 py-1 text-sm font-medium text-white hover:bg-green-700">{{ t('KANBAN.SAVE') }}</button>
          </form>
        </div>
        <template v-if="goalValue">
          <div class="mt-3 h-6 overflow-hidden rounded bg-white dark:bg-slate-700">
            <div class="flex h-6 items-center justify-end rounded bg-green-500 pr-2 text-xs font-bold text-white" :style="{ width: `${Math.max(goalProgress.percent, goalProgress.won ? 8 : 0)}%` }">{{ formatPercent(goalProgress.percent) }}</div>
          </div>
          <p class="mt-2 text-sm font-medium text-green-900 dark:text-green-100">
            {{ t('KANBAN.REPORTS_GOAL_PROGRESS', { won: formatBRL(goalProgress.won), goal: formatBRL(goalValue), remaining: formatBRL(goalProgress.remaining) }) }}
          </p>
        </template>
        <p v-else class="mt-2 text-sm text-green-800 dark:text-green-200">{{ t('KANBAN.REPORTS_GOAL_EMPTY') }}</p>
      </section>

      <section
        class="rounded-lg border border-slate-200 bg-white p-4 dark:border-slate-700 dark:bg-slate-800"
      >
        <h3 class="text-lg font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.REPORTS_FUNNEL') }}
        </h3>
        <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
          {{ t('KANBAN.REPORTS_FUNNEL_HELP') }}
        </p>
        <p
          v-if="cohort"
          class="mt-1 text-sm font-medium text-slate-700 dark:text-slate-200"
        >
          {{
            t('KANBAN.REPORTS_FUNNEL_COHORT', {
              total: cohort.total,
              won: cohort.won,
              lost: cohort.lost,
            })
          }}
        </p>
        <p
          v-if="!cohort || cohort.total === 0"
          class="mt-3 text-sm text-slate-500 dark:text-slate-400"
        >
          {{ t('KANBAN.REPORTS_FUNNEL_EMPTY') }}
        </p>
        <ol v-else class="mt-4 flex flex-col gap-4">
          <li v-for="(stage, stageIndex) in funnel" :key="stage.stage_id">
            <div class="flex flex-wrap items-baseline justify-between gap-x-3">
              <span
                class="min-w-0 truncate text-sm font-medium text-slate-800 dark:text-slate-100"
                :title="stage.name"
              >
                {{ stage.name }}
              </span>
              <span class="text-sm tabular-nums text-slate-600 dark:text-slate-300">
                {{ t('KANBAN.REPORTS_FUNNEL_REACHED', { count: stage.reached }) }}
                · {{ formatPercent(stage.share_of_first) }}
              </span>
            </div>
            <div class="mt-1 h-5 rounded bg-slate-100 dark:bg-slate-700">
              <div
                class="h-5 rounded" :class="chartColor(stageIndex).bar"
                :style="{ width: `${barWidth(stage.share_of_first, 100)}%` }"
              />
            </div>
            <p
              v-if="stage.conversion_to_next !== null"
              class="mt-1 text-xs font-medium text-slate-500 dark:text-slate-400"
            >
              ↓
              {{
                t('KANBAN.REPORTS_FUNNEL_TO_NEXT', {
                  value: formatPercent(stage.conversion_to_next).replace('%', ''),
                })
              }}
            </p>
          </li>
        </ol>
      </section>

      <section
        class="rounded-lg border border-slate-200 bg-white p-4 dark:border-slate-700 dark:bg-slate-800"
      >
        <h3 class="text-lg font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.REPORTS_RANKING') }}
        </h3>
        <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
          {{ t('KANBAN.REPORTS_RANKING_HELP') }}
        </p>
        <p
          v-if="ranking.length === 0"
          class="mt-3 text-sm text-slate-500 dark:text-slate-400"
        >
          {{ t('KANBAN.REPORTS_RANKING_EMPTY') }}
        </p>
        <div v-else class="mt-4 flex flex-col gap-2">
          <div
            class="grid grid-cols-[minmax(0,1fr)_auto_auto] items-baseline gap-x-3 text-xs font-medium uppercase tracking-wide text-slate-500 dark:text-slate-400 sm:grid-cols-[minmax(0,1fr)_6rem_5rem_8rem]"
          >
            <span>{{ t('KANBAN.REPORTS_RANKING_AGENT') }}</span>
            <span class="text-right">
              {{ t('KANBAN.REPORTS_RANKING_CONVERSATIONS') }}
            </span>
            <span class="hidden text-right sm:block">
              {{ t('KANBAN.REPORTS_RANKING_WON') }}
            </span>
            <span class="text-right">
              {{ t('KANBAN.REPORTS_RANKING_VALUE') }}
            </span>
          </div>
          <div
            v-for="(row, index) in ranking"
            :key="row.user_id || 'none'"
            class="grid grid-cols-[minmax(0,1fr)_auto_auto] items-baseline gap-x-3 border-t border-slate-100 pt-2 text-sm tabular-nums dark:border-slate-700 sm:grid-cols-[minmax(0,1fr)_6rem_5rem_8rem]"
          >
            <span class="min-w-0 truncate text-slate-800 dark:text-slate-100">
              {{ index + 1 }}.
              {{ row.name || t('KANBAN.ASSIGNEE_NONE') }}
              <span class="text-xs text-slate-500 dark:text-slate-400 sm:hidden">
                · {{ row.won_count }} {{ t('KANBAN.REPORTS_RANKING_WON') }}
              </span>
            </span>
            <span class="text-right text-slate-700 dark:text-slate-200">
              {{ row.conversations }}
            </span>
            <span class="hidden text-right text-slate-700 dark:text-slate-200 sm:block">
              {{ row.won_count }}
            </span>
            <span class="text-right font-medium text-slate-900 dark:text-white">
              {{ formatCents(row.won_value_cents) }}
            </span>
          </div>
        </div>
      </section>

      <section
        class="rounded-lg border border-slate-200 bg-white p-4 dark:border-slate-700 dark:bg-slate-800"
      >
        <h3 class="text-lg font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.REPORTS_LOSS_REASONS_PERIOD') }}
        </h3>
        <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
          {{ t('KANBAN.REPORTS_LOSS_HELP') }}
        </p>
        <p
          v-if="lossReasons.length === 0"
          class="mt-2 text-sm text-slate-500 dark:text-slate-400"
        >
          {{ t('KANBAN.REPORTS_LOSS_EMPTY') }}
        </p>
        <ul v-else class="mt-4 flex flex-col gap-3">
          <li
            v-for="row in lossReasons"
            :key="row.label"
            class="flex items-center gap-3"
          >
            <span
              class="w-32 shrink-0 truncate text-sm text-slate-700 dark:text-slate-200 sm:w-48"
              :title="row.label"
            >
              {{ row.label }}
            </span>
            <div class="h-4 min-w-0 flex-1 rounded bg-slate-100 dark:bg-slate-700">
              <div
                class="h-4 rounded bg-rose-500"
                :style="{ width: `${row.width}%` }"
              />
            </div>
            <span
              class="w-8 shrink-0 text-right text-sm font-medium tabular-nums text-slate-700 dark:text-slate-200"
            >
              {{ row.count }}
            </span>
          </li>
        </ul>
      </section>
    </template>

    <p
      v-if="deals.length === 0"
      class="text-sm text-slate-500 dark:text-slate-400"
    >
      {{ t('KANBAN.REPORTS_NO_DATA') }}
    </p>
    <template v-else>
      <section
        class="rounded-lg border border-slate-200 bg-white p-4 dark:border-slate-700 dark:bg-slate-800"
      >
        <h3 class="text-lg font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.REPORTS_VALUE_BY_STAGE') }}
        </h3>
        <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
          {{ t('KANBAN.REPORTS_VALUE_BY_STAGE_HELP') }}
        </p>
        <ul class="mt-4 flex flex-col gap-3">
          <li
            v-for="(stage, stageIndex) in valueByStage"
            :key="stage.id"
            class="flex items-center gap-3"
          >
            <span
              class="w-32 shrink-0 truncate text-sm text-slate-700 dark:text-slate-200 sm:w-48"
              :title="stage.name"
            >
              {{ stage.name }} · {{ stage.count }}
            </span>
            <div class="h-4 min-w-0 flex-1 rounded bg-slate-100 dark:bg-slate-700">
              <div
                class="h-4 rounded" :class="chartColor(stageIndex).bar"
                :style="{ width: `${stage.width}%` }"
              />
            </div>
            <span
              class="shrink-0 text-right text-sm font-medium tabular-nums text-slate-700 dark:text-slate-200"
            >
              {{ formatBRL(stage.value) }}
            </span>
          </li>
        </ul>
      </section>
      <section
        class="rounded-lg border border-slate-200 bg-white p-4 dark:border-slate-700 dark:bg-slate-800"
      >
        <h3 class="text-lg font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.REPORTS_WON_VS_LOST_BY_MONTH') }}
        </h3>
        <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
          {{ t('KANBAN.REPORTS_MONTHLY_HELP') }}
        </p>
        <div class="mt-4 flex h-48 items-end gap-2 sm:gap-3">
          <div
            v-for="month in monthly"
            :key="month.key"
            class="flex h-full min-w-0 flex-1 flex-col items-center justify-end gap-1"
          >
            <div class="flex w-full flex-1 items-end justify-center gap-1">
              <div
                class="flex h-full w-5 flex-col justify-end sm:w-6"
                :title="`${t('KANBAN.REPORTS_WON')}: ${formatBRL(month.wonValue)} (${month.wonCount})`"
              >
                <div
                  class="w-full rounded-t bg-green-500"
                  :style="{ height: `${month.wonHeight}%` }"
                />
              </div>
              <div
                class="flex h-full w-5 flex-col justify-end sm:w-6"
                :title="`${t('KANBAN.REPORTS_LOST')}: ${formatBRL(month.lostValue)} (${month.lostCount})`"
              >
                <div
                  class="w-full rounded-t bg-rose-500"
                  :style="{ height: `${month.lostHeight}%` }"
                />
              </div>
            </div>
            <span class="text-xs text-slate-500 dark:text-slate-400">
              {{ month.label }}
            </span>
          </div>
        </div>
        <p class="mt-3 flex items-center gap-4 text-xs text-slate-500 dark:text-slate-400">
          <span class="flex items-center gap-1">
            <span class="inline-block h-3 w-3 rounded-sm bg-green-500" />
            {{ t('KANBAN.REPORTS_WON') }}
          </span>
          <span class="flex items-center gap-1">
            <span class="inline-block h-3 w-3 rounded-sm bg-rose-500" />
            {{ t('KANBAN.REPORTS_LOST') }}
          </span>
        </p>
      </section>
      <section
        class="rounded-lg border border-slate-200 bg-white p-4 dark:border-slate-700 dark:bg-slate-800"
      >
        <h3 class="text-lg font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.LTV_TOP_CUSTOMERS') }}
        </h3>
        <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
          {{ t('KANBAN.REPORTS_LTV_HELP') }}
        </p>
        <p
          v-if="customerLtv.length === 0"
          class="mt-2 text-sm text-slate-500 dark:text-slate-400"
        >
          {{ t('KANBAN.LTV_NO_DATA') }}
        </p>
        <ol v-else class="mt-4 flex flex-col gap-2">
          <li
            v-for="(row, index) in customerLtv"
            :key="row.contact_id"
            class="flex items-center gap-3 text-sm"
          >
            <span
              class="w-6 shrink-0 text-right font-medium text-slate-500 dark:text-slate-400"
            >
              {{ index + 1 }}.
            </span>
            <span class="min-w-0 flex-1 truncate text-slate-700 dark:text-slate-200">
              {{ row.name }}
            </span>
            <span class="shrink-0 text-xs text-slate-500 dark:text-slate-400">
              {{ t('KANBAN.LTV_WON_DEALS', { count: row.won_count }) }}
            </span>
            <span class="shrink-0 font-medium tabular-nums text-slate-900 dark:text-white">
              {{ formatBRL((row.total_in_cents || 0) / 100) }}
            </span>
          </li>
        </ol>
      </section>
    </template>
  </div>
</template>
