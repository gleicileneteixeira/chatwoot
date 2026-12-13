<script setup>
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import CardLayout from 'dashboard/components-next/CardLayout.vue';
import SearchResultSection from './SearchResultSection.vue';

defineProps({
  tasks: {
    type: Array,
    default: () => [],
  },
  query: {
    type: String,
    default: '',
  },
  isFetching: {
    type: Boolean,
    default: false,
  },
  showTitle: {
    type: Boolean,
    default: true,
  },
});

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const statusLabel = task => {
  if (task.done) return t('SEARCH.ADVANCED.TASK_DONE');
  if (task.overdue) return t('SEARCH.ADVANCED.TASK_OVERDUE');
  return t('SEARCH.ADVANCED.TASK_PENDING');
};

const statusClass = task => {
  if (task.done) return 'bg-n-slate-3 text-n-slate-11';
  if (task.overdue) return 'bg-n-ruby-3 text-n-ruby-11';
  return 'bg-n-amber-3 text-n-amber-11';
};

const formatDue = scheduledAt => {
  if (!scheduledAt) return t('SEARCH.ADVANCED.TASK_NO_DUE');
  return new Date(scheduledAt * 1000).toLocaleString('pt-BR', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });
};

// Clicar leva ao kanban do funil, com a gaveta do negócio aberta já
// na seção de tarefas.
const taskRoute = task =>
  accountScopedRoute(
    'kanban_dashboard',
    {},
    { pipeline_id: task.pipelineId, deal_id: task.dealId, section: 'tasks' }
  );
</script>

<template>
  <SearchResultSection
    :title="$t('SEARCH.SECTION.TASKS')"
    :empty="!tasks.length"
    :query="query"
    :show-title="showTitle"
    :is-fetching="isFetching"
  >
    <ul v-if="tasks.length" class="space-y-3 list-none">
      <li v-for="task in tasks" :key="task.id">
        <router-link :to="taskRoute(task)">
          <CardLayout
            layout="row"
            class="[&>div]:justify-start [&>div]:px-4 [&>div]:py-3 [&>div]:items-start hover:bg-n-slate-2 dark:hover:bg-n-solid-3"
          >
            <span
              class="i-lucide-check-square size-5 mt-0.5 flex-shrink-0 text-n-slate-11"
            />
            <div class="min-w-0 flex flex-col items-start gap-1 w-full">
              <div class="flex items-center min-w-0 justify-between gap-2 w-full">
                <h5
                  class="text-sm font-medium truncate min-w-0 text-n-slate-12 py-1"
                >
                  {{ task.title }}
                </h5>
                <span
                  class="text-xs font-medium flex-shrink-0 rounded-full px-2 py-0.5"
                  :class="statusClass(task)"
                >
                  {{ statusLabel(task) }}
                </span>
              </div>
              <p class="m-0 text-sm truncate w-full text-n-slate-11">
                {{
                  [
                    formatDue(task.scheduledAt),
                    task.dealName,
                    task.contactName,
                    task.pipelineName,
                    task.stageName,
                  ]
                    .filter(Boolean)
                    .join(' · ')
                }}
              </p>
            </div>
          </CardLayout>
        </router-link>
      </li>
    </ul>
  </SearchResultSection>
</template>
