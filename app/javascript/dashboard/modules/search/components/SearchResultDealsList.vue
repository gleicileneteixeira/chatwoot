<script setup>
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import CardLayout from 'dashboard/components-next/CardLayout.vue';
import SearchResultSection from './SearchResultSection.vue';

defineProps({
  deals: {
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

const statusLabel = status =>
  t(`KANBAN.STATUS_${(status || 'open').toUpperCase()}`);

const formatAmount = amountInCents =>
  new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format((amountInCents || 0) / 100);

// Clicar leva ao kanban do funil do negócio, já com a gaveta aberta.
const dealRoute = deal =>
  accountScopedRoute(
    'kanban_dashboard',
    {},
    { pipeline_id: deal.pipelineId, deal_id: deal.id }
  );
</script>

<template>
  <SearchResultSection
    :title="$t('SEARCH.SECTION.DEALS')"
    :empty="!deals.length"
    :query="query"
    :show-title="showTitle"
    :is-fetching="isFetching"
  >
    <ul v-if="deals.length" class="space-y-3 list-none">
      <li v-for="deal in deals" :key="deal.id">
        <router-link :to="dealRoute(deal)">
          <CardLayout
            layout="row"
            class="[&>div]:justify-start [&>div]:px-4 [&>div]:py-3 [&>div]:items-start hover:bg-n-slate-2 dark:hover:bg-n-solid-3"
          >
            <span
              class="i-lucide-kanban-square size-5 mt-0.5 flex-shrink-0 text-n-slate-11"
            />
            <div class="min-w-0 flex flex-col items-start gap-1 w-full">
              <div class="flex items-center min-w-0 justify-between gap-2 w-full">
                <h5
                  class="text-sm font-medium truncate min-w-0 text-n-slate-12 py-1"
                >
                  {{ deal.name }}
                </h5>
                <span class="text-sm font-medium flex-shrink-0 text-n-slate-12">
                  {{ formatAmount(deal.amountInCents) }}
                </span>
              </div>
              <p class="m-0 text-sm truncate w-full text-n-slate-11">
                {{
                  [
                    deal.contactName,
                    deal.pipelineName,
                    deal.stageName,
                    statusLabel(deal.status),
                    deal.assigneeName,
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
