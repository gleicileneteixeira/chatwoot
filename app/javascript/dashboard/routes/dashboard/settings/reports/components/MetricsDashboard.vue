<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import LiveReportsAPI from 'dashboard/api/liveReports';

const { t, locale } = useI18n();
const store = useStore();
const agents = useMapGetter('agents/getAgents');
const agentStatus = useMapGetter('agents/getAgentStatus');

const presets = ['today', 'yesterday', 'week', 'month', 'custom'];
const preset = ref('month');
const selectedUserId = ref('');
const customSince = ref('');
const customUntil = ref('');
const metrics = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
const errorDetail = ref('');

const numberFormatter = computed(
  () => new Intl.NumberFormat(locale.value || 'pt-BR')
);
const currencyFormatter = computed(
  () =>
    new Intl.NumberFormat(locale.value || 'pt-BR', {
      style: 'currency',
      currency: 'BRL',
      maximumFractionDigits: 0,
    })
);

const formatNumber = value => numberFormatter.value.format(value || 0);
const formatMoney = cents => currencyFormatter.value.format((cents || 0) / 100);
const formatDelta = delta =>
  `${delta > 0 ? '+' : ''}${formatNumber(delta || 0)}`;
const deltaClass = (delta, lowerIsBetter = false) => {
  if (!delta) return 'text-slate-400';
  const good = lowerIsBetter ? delta < 0 : delta > 0;
  return good ? 'text-emerald-400' : 'text-rose-400';
};

const formatDuration = seconds => {
  if (seconds === null || seconds === undefined) return '—';
  if (seconds < 60) return `${Math.round(seconds)}s`;
  if (seconds < 3600) return `${Math.round(seconds / 60)}min`;
  if (seconds < 86400) return `${Math.round(seconds / 3600)}h`;
  return `${Math.round(seconds / 86400)}d`;
};

const channelLabel = row => {
  const type = row.channel_type || '';
  if (type.includes('Whatsapp')) return row.name;
  if (type.includes('Tiktok')) return t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHANNELS.TIKTOK');
  if (type.includes('WebWidget')) return t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHANNELS.WEB');
  if (type.includes('Instagram')) return t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHANNELS.INSTAGRAM');
  if (type.includes('Facebook')) return t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHANNELS.FACEBOOK');
  if (type.includes('Email')) return t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHANNELS.EMAIL');
  if (type.includes('Sms')) return t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHANNELS.SMS');
  if (type.includes('Telegram')) return t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHANNELS.TELEGRAM');
  return row.name || t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHANNELS.OTHER');
};

const channelRows = computed(() => metrics.value?.messages_received?.by_channel || []);
const maxChannelCount = computed(() =>
  Math.max(1, ...channelRows.value.map(row => row.count || 0))
);
const barWidth = count => `${Math.max(2, ((count || 0) / maxChannelCount.value) * 100)}%`;

const sourceRows = computed(() => metrics.value?.lead_sources || []);
const sourceTotal = computed(() =>
  sourceRows.value.reduce((sum, row) => sum + (row.count || 0), 0)
);
const donutColors = ['#facc15', '#a78bfa', '#34d399', '#38bdf8', '#fb7185', '#f97316'];
const donutSegments = computed(() => {
  const circumference = 2 * Math.PI * 70;
  let offset = 0;
  return sourceRows.value.map((row, index) => {
    const length = sourceTotal.value
      ? ((row.count || 0) / sourceTotal.value) * circumference
      : 0;
    const segment = {
      ...row,
      color: donutColors[index % donutColors.length],
      dasharray: `${Math.max(0, length - 3)} ${circumference}`,
      dashoffset: -offset,
    };
    offset += length;
    return segment;
  });
});

const overviewCards = computed(() => {
  const overview = metrics.value?.overview || {};
  return [
    ['OPEN', overview.open],
    ['UNANSWERED', overview.unattended],
    ['UNASSIGNED', overview.unassigned],
    ['PENDING', overview.pending],
  ];
});

const statusCards = computed(() => [
  ['AVAILABLE', agentStatus.value?.online || 0],
  ['BUSY', agentStatus.value?.busy || 0],
  ['OFFLINE', agentStatus.value?.offline || 0],
]);

const rangeForPreset = () => {
  const now = new Date();
  const startOfDay = date => new Date(date.getFullYear(), date.getMonth(), date.getDate());
  if (preset.value === 'today') return [startOfDay(now), now];
  if (preset.value === 'yesterday') {
    const start = startOfDay(now);
    start.setDate(start.getDate() - 1);
    return [start, startOfDay(now)];
  }
  if (preset.value === 'week') {
    const start = startOfDay(now);
    start.setDate(start.getDate() - 6);
    return [start, now];
  }
  if (preset.value === 'custom' && customSince.value && customUntil.value) {
    const end = new Date(`${customUntil.value}T00:00:00`);
    end.setDate(end.getDate() + 1);
    return [new Date(`${customSince.value}T00:00:00`), end];
  }
  return [new Date(now.getFullYear(), now.getMonth(), 1), now];
};

const fetchMetrics = async () => {
  const [since, until] = rangeForPreset();
  isLoading.value = true;
  hasError.value = false;
  errorDetail.value = '';
  try {
    const { data } = await LiveReportsAPI.getMetricsDashboard({
      since: since.toISOString(),
      until: until.toISOString(),
      user_id: selectedUserId.value || undefined,
    });
    metrics.value = data;
  } catch (error) {
    hasError.value = true;
    // Mostra a causa de verdade (status + mensagem do servidor), nunca só
    // o erro genérico — foi assim que o erro ficou escondido.
    const status = error?.response?.status;
    const serverMessage =
      error?.response?.data?.error || error?.response?.data?.message;
    errorDetail.value = [status, serverMessage || error?.message]
      .filter(Boolean)
      .join(' · ');
  } finally {
    isLoading.value = false;
  }
};

watch([preset, selectedUserId, customSince, customUntil], fetchMetrics);
onMounted(() => {
  store.dispatch('agents/get');
  fetchMetrics();
});
</script>

<template>
  <section class="flex flex-col gap-4">
    <div class="flex flex-wrap items-center gap-2">
      <div class="flex flex-wrap gap-1 rounded-full bg-n-alpha-2 p-1">
        <button
          v-for="item in presets"
          :key="item"
          type="button"
          class="min-h-9 rounded-full px-3 text-sm font-medium"
          :class="
            preset === item
              ? 'bg-n-brand text-white'
              : 'text-n-slate-11 hover:bg-n-alpha-2'
          "
          @click="preset = item"
        >
          {{ t(`OVERVIEW_REPORTS.METRICS_DASHBOARD.${item.toUpperCase()}`) }}
        </button>
      </div>
      <template v-if="preset === 'custom'">
        <label class="flex items-center gap-2 text-sm text-n-slate-11">
          {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.START_DATE') }}
          <input
            v-model="customSince"
            type="date"
            class="min-h-9 rounded-lg border border-n-weak bg-n-solid-1 px-2 text-n-slate-12"
          />
        </label>
        <label class="flex items-center gap-2 text-sm text-n-slate-11">
          {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.END_DATE') }}
          <input
            v-model="customUntil"
            type="date"
            class="min-h-9 rounded-lg border border-n-weak bg-n-solid-1 px-2 text-n-slate-12"
          />
        </label>
      </template>
      <select
        v-model="selectedUserId"
        class="min-h-9 max-w-full rounded-full border border-n-weak bg-n-solid-1 px-3 text-sm text-n-slate-12"
        :aria-label="t('OVERVIEW_REPORTS.METRICS_DASHBOARD.SELECT_USER')"
      >
        <option value="">
          {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.ALL_USERS') }} ·
          {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.SELECT_USER') }}
        </option>
        <option v-for="agent in agents" :key="agent.id" :value="agent.id">
          {{ agent.name }}
        </option>
      </select>
      <RouterLink
        :to="{ name: 'conversation_reports' }"
        class="ms-auto inline-flex min-h-9 items-center rounded-full border border-n-weak px-3 text-sm font-medium text-n-slate-12"
      >
        {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.SETTINGS') }}
      </RouterLink>
    </div>

    <p v-if="isLoading" class="py-10 text-center text-n-slate-11">
      {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.LOADING') }}
    </p>
    <div v-else-if="hasError" class="py-10 text-center">
      <p class="text-n-slate-11">
        {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.ERROR') }}
      </p>
      <p v-if="errorDetail" class="mt-1 break-words text-sm text-n-slate-11">
        {{
          t('OVERVIEW_REPORTS.METRICS_DASHBOARD.ERROR_DETAIL', {
            detail: errorDetail,
          })
        }}
      </p>
      <button
        type="button"
        class="mt-3 min-h-9 rounded-full bg-n-brand px-4 text-sm font-medium text-white"
        @click="fetchMetrics"
      >
        {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.RETRY') }}
      </button>
    </div>

    <template v-else-if="metrics">
      <div class="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-12">
        <article class="rounded-2xl bg-slate-900 p-5 text-white sm:col-span-2 xl:col-span-4 xl:row-span-2">
          <div class="flex items-start justify-between gap-3">
            <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
              {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.MESSAGES_RECEIVED') }}
            </h3>
            <div class="text-end">
              <p class="text-4xl font-bold leading-none text-emerald-400">
                {{ formatNumber(metrics.messages_received.total) }}
              </p>
              <p class="mt-1 text-xs" :class="deltaClass(metrics.messages_received.delta)">
                {{ formatDelta(metrics.messages_received.delta) }}
                {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.IN_PERIOD') }}
              </p>
            </div>
          </div>
          <ul class="mt-6 flex flex-col gap-4">
            <li v-for="row in channelRows" :key="row.inbox_id">
              <div class="mb-1 flex items-center justify-between gap-3 text-sm">
                <span class="min-w-0 truncate">{{ channelLabel(row) }}</span>
                <span class="font-semibold text-emerald-400">{{ formatNumber(row.count) }}</span>
              </div>
              <svg class="h-1.5 w-full" aria-hidden="true">
                <rect width="100%" height="6" rx="3" fill="#334155" />
                <rect :width="barWidth(row.count)" height="6" rx="3" fill="#facc15" />
              </svg>
            </li>
            <li v-if="!channelRows.length" class="text-sm text-slate-400">
              {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.NO_DATA') }}
            </li>
          </ul>
        </article>

        <article class="rounded-2xl bg-slate-900 p-5 text-white xl:col-span-2">
          <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.IN_PROGRESS') }}
          </h3>
          <p class="mt-3 text-4xl font-bold text-violet-400">
            {{ formatNumber(metrics.conversations_in_progress.total) }}
          </p>
          <p class="mt-4 text-sm" :class="deltaClass(metrics.conversations_in_progress.delta)">
            {{ formatDelta(metrics.conversations_in_progress.delta) }}
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.IN_PERIOD') }}
          </p>
        </article>

        <article class="rounded-2xl bg-slate-900 p-5 text-white xl:col-span-2">
          <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.UNANSWERED') }}
          </h3>
          <p class="mt-3 text-4xl font-bold text-violet-400">
            {{ formatNumber(metrics.conversations_unanswered.total) }}
          </p>
          <p class="mt-4 text-sm" :class="deltaClass(metrics.conversations_unanswered.delta, true)">
            {{ formatDelta(metrics.conversations_unanswered.delta) }}
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.IN_PERIOD') }}
          </p>
        </article>

        <article class="rounded-2xl bg-slate-900 p-5 text-white sm:col-span-2 xl:col-span-4 xl:row-span-2">
          <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.LEAD_SOURCES') }}
          </h3>
          <div class="mt-4 flex flex-wrap items-center gap-5">
            <svg viewBox="0 0 180 180" class="h-40 w-40 shrink-0 -rotate-90" aria-hidden="true">
              <circle cx="90" cy="90" r="70" fill="none" stroke="#334155" stroke-width="14" />
              <circle
                v-for="segment in donutSegments"
                :key="segment.inbox_id"
                cx="90"
                cy="90"
                r="70"
                fill="none"
                :stroke="segment.color"
                stroke-width="14"
                :stroke-dasharray="segment.dasharray"
                :stroke-dashoffset="segment.dashoffset"
              />
            </svg>
            <ul class="flex min-w-40 flex-1 flex-col gap-2 text-sm">
              <li
                v-for="(segment, index) in donutSegments"
                :key="segment.inbox_id"
                class="flex items-center justify-between gap-3"
              >
                <span class="flex min-w-0 items-center gap-2">
                  <svg class="h-2.5 w-2.5 shrink-0" aria-hidden="true">
                    <circle cx="5" cy="5" r="5" :fill="donutColors[index % donutColors.length]" />
                  </svg>
                  <span class="truncate">{{ channelLabel(segment) }}</span>
                </span>
                <span class="font-semibold">{{ formatNumber(segment.count) }}</span>
              </li>
              <li v-if="!donutSegments.length" class="text-slate-400">
                {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.NO_DATA') }}
              </li>
            </ul>
          </div>
        </article>

        <article class="rounded-2xl bg-slate-900 p-5 text-white xl:col-span-2">
          <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.RESPONSE_TIME') }}
          </h3>
          <p class="mt-3 text-4xl font-bold text-emerald-400">
            {{ formatDuration(metrics.response_time.average_seconds) }}
          </p>
          <p
            v-if="metrics.response_time.delta_seconds !== null"
            class="mt-4 text-sm"
            :class="deltaClass(metrics.response_time.delta_seconds, true)"
          >
            {{ formatDelta(metrics.response_time.delta_seconds) }}s
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.IN_PERIOD') }}
          </p>
        </article>

        <article class="rounded-2xl bg-slate-900 p-5 text-white xl:col-span-2">
          <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.LONGEST_WAITING') }}
          </h3>
          <p class="mt-3 text-4xl font-bold text-violet-400">
            {{ formatDuration(metrics.longest_waiting_seconds) }}
          </p>
        </article>

        <article
          v-for="card in [
            ['DEALS_WON', metrics.deals.won],
            ['DEALS_ACTIVE', metrics.deals.active],
            ['DEALS_LOST', metrics.deals.lost],
            ['DEALS_WITHOUT_TASKS', metrics.deals.without_active_tasks],
          ]"
          :key="card[0]"
          class="rounded-2xl bg-slate-900 p-5 text-white xl:col-span-2"
        >
          <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
            {{ t(`OVERVIEW_REPORTS.METRICS_DASHBOARD.${card[0]}`) }}
          </h3>
          <p class="mt-3 text-4xl font-bold text-violet-400">
            {{ formatNumber(card[1].total) }}
          </p>
          <p class="mt-1 text-sm text-slate-300">{{ formatMoney(card[1].amount_in_cents) }}</p>
          <p class="mt-4 text-sm" :class="deltaClass(card[1].delta, card[0] === 'DEALS_LOST' || card[0] === 'DEALS_WITHOUT_TASKS')">
            {{ formatDelta(card[1].delta) }}
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.IN_PERIOD') }}
          </p>
        </article>

        <article class="rounded-2xl bg-slate-900 p-5 text-white sm:col-span-2 xl:col-span-4">
          <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.TASKS') }}
          </h3>
          <p class="mt-3 text-4xl font-bold text-violet-400">
            {{ formatNumber(metrics.tasks.total) }}
          </p>
          <p class="mt-1 text-sm text-slate-300">
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.TASKS_DONE', { count: formatNumber(metrics.tasks.done) }) }}
          </p>
          <p class="mt-4 text-sm" :class="deltaClass(metrics.tasks.delta)">
            {{ formatDelta(metrics.tasks.delta) }}
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.IN_PERIOD') }}
          </p>
        </article>
      </div>

      <div class="grid grid-cols-1 gap-3 lg:grid-cols-3">
        <article class="rounded-2xl bg-slate-900 p-5 text-white lg:col-span-2">
          <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.OVERVIEW') }}
          </h3>
          <div class="mt-4 grid grid-cols-2 gap-4 md:grid-cols-4">
            <div v-for="card in overviewCards" :key="card[0]">
              <p class="text-sm text-slate-400">
                {{ t(`OVERVIEW_REPORTS.METRICS_DASHBOARD.${card[0]}`) }}
              </p>
              <p class="mt-1 text-3xl font-bold">{{ formatNumber(card[1]) }}</p>
            </div>
          </div>
        </article>
        <article class="rounded-2xl bg-slate-900 p-5 text-white">
          <h3 class="text-xs font-semibold uppercase tracking-wide text-slate-300">
            {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.AGENT_STATUS') }}
          </h3>
          <div class="mt-4 grid grid-cols-3 gap-3">
            <div v-for="card in statusCards" :key="card[0]">
              <p class="truncate text-sm text-slate-400">
                {{ t(`OVERVIEW_REPORTS.METRICS_DASHBOARD.${card[0]}`) }}
              </p>
              <p class="mt-1 text-3xl font-bold">{{ formatNumber(card[1]) }}</p>
            </div>
          </div>
        </article>
      </div>
    </template>
  </section>
</template>
