<script setup>
import ReportHeader from './components/ReportHeader.vue';
import MetricsDashboard from './components/MetricsDashboard.vue';
import ConversationHeatmapContainer from './components/heatmaps/ConversationHeatmapContainer.vue';
import ResolutionHeatmapContainer from './components/heatmaps/ResolutionHeatmapContainer.vue';
import AgentLiveReportContainer from './components/AgentLiveReportContainer.vue';
import TeamLiveReportContainer from './components/TeamLiveReportContainer.vue';
</script>

<template>
  <ReportHeader :header-title="$t('OVERVIEW_REPORTS.HEADER')" />
  <div class="flex flex-col gap-4 pb-6">
    <MetricsDashboard />
    <details class="rounded-2xl border border-n-weak p-4">
      <summary class="cursor-pointer font-medium text-n-slate-12">
        {{ $t('OVERVIEW_REPORTS.METRICS_DASHBOARD.DETAILS') }}
      </summary>
      <div class="mt-4 flex flex-col gap-4">
        <ConversationHeatmapContainer />
        <ResolutionHeatmapContainer />
        <AgentLiveReportContainer />
        <TeamLiveReportContainer />
      </div>
    </details>
  </div>
</template>
