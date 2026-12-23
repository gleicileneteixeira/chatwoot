<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { aggregateByDay } from './barChartData';

const props = defineProps({
  heatmapData: {
    type: Array,
    default: () => [],
  },
  numberOfRows: {
    type: Number,
    default: 7,
  },
  isLoading: {
    type: Boolean,
    default: false,
  },
  colorScheme: {
    type: String,
    default: 'blue',
    validator: value => ['blue', 'green'].includes(value),
  },
});

const { t, locale } = useI18n();

const summary = computed(() => aggregateByDay(props.heatmapData));
const barClass = computed(() =>
  props.colorScheme === 'green' ? 'bg-n-teal-9' : 'bg-n-blue-9'
);

const formatNumber = value =>
  new Intl.NumberFormat(locale.value || 'pt-BR', {
    maximumFractionDigits: 1,
  }).format(value || 0);

const formatDay = date =>
  new Intl.DateTimeFormat(locale.value || 'pt-BR', {
    weekday: 'short',
    day: '2-digit',
    month: '2-digit',
  }).format(date);

const formatHour = hour => `${String(hour).padStart(2, '0')}h`;
</script>

<template>
  <div class="flex w-full flex-col gap-4">
    <template v-if="isLoading">
      <div
        v-for="ii in numberOfRows"
        :key="ii"
        class="h-8 w-full animate-loader-pulse rounded-lg bg-n-slate-3 dark:bg-n-slate-1"
      />
    </template>

    <template v-else-if="summary.days.length">
      <div class="flex flex-wrap gap-x-6 gap-y-2 text-sm text-n-slate-11">
        <span>
          {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHART_TOTAL') }}:
          <strong class="text-base text-n-slate-12">
            {{ formatNumber(summary.total) }}
          </strong>
        </span>
        <span>
          {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHART_DAILY_AVERAGE') }}:
          <strong class="text-base text-n-slate-12">
            {{ formatNumber(summary.dailyAverage) }}
          </strong>
        </span>
        <span v-if="summary.peakHour">
          {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.CHART_PEAK_HOUR') }}:
          <strong class="text-base text-n-slate-12">
            {{ formatHour(summary.peakHour.hour) }} ·
            {{ formatNumber(summary.peakHour.total) }}
          </strong>
        </span>
      </div>

      <ul class="flex flex-col gap-2">
        <li
          v-for="day in summary.days"
          :key="day.dayKey"
          class="grid grid-cols-[92px_1fr_48px] items-center gap-3"
        >
          <span class="truncate text-sm font-medium capitalize text-n-slate-12">
            {{ formatDay(day.date) }}
          </span>
          <span class="h-6 overflow-hidden rounded-md bg-n-alpha-2">
            <span
              class="block h-full rounded-md"
              :class="barClass"
              :style="{ width: `${day.widthPercent}%` }"
            />
          </span>
          <span class="text-end text-sm font-bold text-n-slate-12">
            {{ formatNumber(day.total) }}
          </span>
        </li>
      </ul>
    </template>

    <p v-else class="py-8 text-center text-sm text-n-slate-11">
      {{ t('OVERVIEW_REPORTS.METRICS_DASHBOARD.NO_DATA') }}
    </p>
  </div>
</template>
