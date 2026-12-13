<script setup>
import { useI18n } from 'vue-i18n';
import ContactHovercard from 'dashboard/components-next/contact-hovercard/ContactHovercard.vue';

const props = defineProps({
  deals: {
    type: Array,
    default: () => [],
  },
  stages: {
    type: Array,
    default: () => [],
  },
  // Total real (com filtros), para o "mostrando X de Y".
  total: {
    type: Number,
    default: 0,
  },
});

const emit = defineEmits(['select-deal', 'load-more']);

const { t } = useI18n();

// Rolar a lista até perto do fim carrega a página seguinte.
const onListScroll = event => {
  const el = event.target;
  if (el.scrollTop + el.clientHeight < el.scrollHeight - 240) return;
  if (props.deals.length < props.total) emit('load-more');
};

const stageName = deal =>
  props.stages.find(stage => stage.id === deal.stage_id)?.name || '';

const statusLabel = deal => {
  if (deal.status === 'won') return t('KANBAN.STATUS_WON');
  if (deal.status === 'lost') return t('KANBAN.STATUS_LOST');
  return t('KANBAN.STATUS_OPEN');
};

const statusBadgeClass = deal => {
  if (deal.status === 'won') return 'bg-green-100 text-green-800 dark:bg-green-900/60 dark:text-green-200';
  if (deal.status === 'lost') return 'bg-red-100 text-red-800 dark:bg-red-900/60 dark:text-red-200';
  return 'bg-slate-100 text-slate-700 dark:bg-slate-700 dark:text-slate-200';
};

const priorityLabel = deal => {
  if (deal.priority_level === 'high') return t('KANBAN.PRIORITY_HIGH');
  if (deal.priority_level === 'medium') return t('KANBAN.PRIORITY_MEDIUM');
  if (deal.priority_level === 'low') return t('KANBAN.PRIORITY_LOW');
  return t('KANBAN.PRIORITY_NONE');
};

const sourceLabel = deal => {
  if (deal.source === 'inbound') return t('KANBAN.DEAL_SOURCE_INBOUND');
  if (deal.source === 'outbound') return t('KANBAN.DEAL_SOURCE_OUTBOUND');
  return t('KANBAN.DEAL_SOURCE_OTHER');
};

const contactTypeLabel = deal => {
  if (deal.contact_type === 'company') {
    return deal.company_name
      ? `${t('KANBAN.CONTACT_TYPE_COMPANY')} · ${deal.company_name}`
      : t('KANBAN.CONTACT_TYPE_COMPANY');
  }
  return t('KANBAN.CONTACT_TYPE_INDIVIDUAL');
};

const scoreLabel = deal => {
  if (deal.score_category === 'hot') return t('KANBAN.LEAD_SCORING_CATEGORY_HOT');
  if (deal.score_category === 'warm') return t('KANBAN.LEAD_SCORING_CATEGORY_WARM');
  return t('KANBAN.LEAD_SCORING_CATEGORY_COLD');
};

const formatAmount = deal =>
  new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format((deal.amount_in_cents || 0) / 100);

const formatDate = value =>
  value ? new Date(value).toLocaleDateString('pt-BR') : '';

// Mesmo cálculo do relógio do card, em horário local: verde para dia
// futuro, amarelo para hoje antes da hora, vermelho para atrasado.
const taskDueState = deal => {
  const nextEvent = deal.next_event;
  if (!nextEvent?.scheduled_at || nextEvent.done) return 'none';
  const due = new Date(nextEvent.scheduled_at);
  const now = new Date();
  if (now > due) return 'overdue';
  const sameDay =
    due.getFullYear() === now.getFullYear() &&
    due.getMonth() === now.getMonth() &&
    due.getDate() === now.getDate();
  return sameDay ? 'due_today' : 'future';
};

const taskDueClass = deal => {
  if (taskDueState(deal) === 'overdue') return 'bg-red-100 text-red-800 dark:bg-red-900/60 dark:text-red-200';
  if (taskDueState(deal) === 'due_today')
    return 'bg-amber-100 text-amber-800 dark:bg-amber-900/60 dark:text-amber-200';
  if (taskDueState(deal) === 'future') return 'bg-green-100 text-green-800 dark:bg-green-900/60 dark:text-green-200';
  return 'bg-slate-100 text-slate-500 dark:bg-slate-700 dark:text-slate-400';
};

const nextTaskText = deal => {
  if (taskDueState(deal) === 'none') return t('KANBAN.NO_TASK');
  const due = new Date(deal.next_event.scheduled_at);
  const dateTime = due.toLocaleString('pt-BR', {
    day: '2-digit',
    month: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  });
  return deal.next_event.title
    ? `${deal.next_event.title} · ${dateTime}`
    : dateTime;
};
</script>

<template>
  <div
    class="flex-1 overflow-auto rounded-lg border border-slate-200 bg-white dark:border-slate-700 dark:bg-slate-900"
    @scroll="onListScroll"
  >
    <table class="w-full min-w-[960px] text-left text-sm">
      <thead>
        <tr class="border-b border-slate-200 bg-slate-50 text-xs uppercase text-slate-500 dark:border-slate-700 dark:bg-slate-800 dark:text-slate-400">
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.DEAL_NAME') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.STAGE') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.STATUS') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.AMOUNT') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.PRIORITY') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.LEAD_SCORING') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.DEAL_SOURCE') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.CONTACT_TYPE') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.PRODUCTS') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.ASSIGNEE') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.CONTACT') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.NEXT_TASK') }}</th>
          <th class="px-3 py-2 font-medium">{{ t('KANBAN.CREATED_AT') }}</th>
        </tr>
      </thead>
      <tbody>
        <tr
          v-for="deal in deals"
          :key="deal.id"
          class="cursor-pointer border-t border-slate-100 hover:bg-slate-50 dark:border-slate-800 dark:hover:bg-slate-800"
          @click="emit('select-deal', deal)"
        >
          <td class="max-w-0 truncate px-3 py-2 font-medium text-slate-900 dark:text-slate-100">
            {{ deal.name }}
          </td>
          <td class="whitespace-nowrap px-3 py-2 text-slate-600 dark:text-slate-300">
            {{ stageName(deal) }}
          </td>
          <td class="whitespace-nowrap px-3 py-2">
            <span
              class="rounded-full px-2 py-0.5 text-xs font-medium"
              :class="statusBadgeClass(deal)"
            >
              {{ statusLabel(deal) }}
            </span>
          </td>
          <td class="whitespace-nowrap px-3 py-2 text-slate-600 dark:text-slate-300">
            {{ formatAmount(deal) }}
          </td>
          <td class="whitespace-nowrap px-3 py-2 text-slate-600 dark:text-slate-300">
            {{ priorityLabel(deal) }}
          </td>
          <td class="whitespace-nowrap px-3 py-2 text-slate-600 dark:text-slate-300">
            <span v-if="(deal.score || 0) > 0">
              {{ scoreLabel(deal) }} · {{ deal.score }}
            </span>
            <span v-else>—</span>
          </td>
          <td class="whitespace-nowrap px-3 py-2 text-slate-600 dark:text-slate-300">
            {{ sourceLabel(deal) }}
          </td>
          <td class="max-w-0 truncate px-3 py-2 text-slate-600 dark:text-slate-300">
            {{ contactTypeLabel(deal) }}
          </td>
          <td class="max-w-0 truncate px-3 py-2 text-slate-600 dark:text-slate-300">
            {{
              deal.products && deal.products.length > 0
                ? deal.products.map(item => item.product_name).join(', ')
                : '—'
            }}
          </td>
          <td class="max-w-0 truncate px-3 py-2 text-slate-600 dark:text-slate-300">
            {{ deal.assignee?.name || deal.creator?.name || '' }}
          </td>
          <td class="max-w-0 truncate px-3 py-2 text-slate-600 dark:text-slate-300">
            <ContactHovercard
              v-if="deal.contact?.id"
              :contact-id="deal.contact.id"
              :contact-name="deal.contact.name"
              :conversation-display-id="deal.conversation?.display_id"
            >
              <span class="truncate">{{ deal.contact.name }}</span>
            </ContactHovercard>
          </td>
          <td class="whitespace-nowrap px-3 py-2">
            <span
              class="rounded-full px-2 py-0.5 text-xs"
              :class="taskDueClass(deal)"
            >
              {{ nextTaskText(deal) }}
            </span>
          </td>
          <td class="whitespace-nowrap px-3 py-2 text-slate-600 dark:text-slate-300">
            {{ formatDate(deal.created_at) }}
          </td>
        </tr>
      </tbody>
    </table>
    <div
      v-if="total > deals.length"
      class="flex items-center justify-center gap-3 border-t border-slate-100 px-3 py-3 dark:border-slate-800"
    >
      <span class="text-xs text-slate-400 dark:text-slate-500">
        {{ t('KANBAN.BOARD_SHOWING', { loaded: deals.length, total }) }}
      </span>
      <button
        type="button"
        class="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700"
        @click="emit('load-more')"
      >
        {{ t('KANBAN.BOARD_LOAD_MORE') }}
      </button>
    </div>
    <p v-if="deals.length === 0" class="p-4 text-sm text-slate-500 dark:text-slate-400">
      {{ t('KANBAN.LIST_EMPTY') }}
    </p>
  </div>
</template>
