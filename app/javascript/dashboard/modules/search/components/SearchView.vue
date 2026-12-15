<script setup>
import { ref, computed, onMounted, onUnmounted, watch } from 'vue';
import { useMapGetter, useStore } from 'dashboard/composables/store.js';
import { useRouter, useRoute } from 'vue-router';
import { useTrack } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useI18n } from 'vue-i18n';
import { useCamelCase } from 'dashboard/composables/useTransformKeys';
import { generateURLParams, parseURLParams } from '../helpers/searchHelper';
import {
  ROLES,
  CONVERSATION_PERMISSIONS,
  CONTACT_PERMISSIONS,
  PORTAL_PERMISSIONS,
} from 'dashboard/constants/permissions.js';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { CONVERSATION_EVENTS } from '../../../helper/AnalyticsHelper/events';

import Policy from 'dashboard/components/policy.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import SearchHeader from './SearchHeader.vue';
import SearchTabs from './SearchTabs.vue';
import SearchResultConversationsList from './SearchResultConversationsList.vue';
import SearchResultMessagesList from './SearchResultMessagesList.vue';
import SearchResultContactsList from './SearchResultContactsList.vue';
import SearchResultArticlesList from './SearchResultArticlesList.vue';
import SearchResultDealsList from './SearchResultDealsList.vue';
import SearchResultTasksList from './SearchResultTasksList.vue';
import SearchAdvancedFilters from './SearchAdvancedFilters.vue';
import SearchFilters from './SearchFilters.vue';
import { INSTALLATION_TYPES } from 'dashboard/constants/installationTypes';

const router = useRouter();
const route = useRoute();
const store = useStore();
const { currentAccount } = useAccount();
const { t } = useI18n();

const PER_PAGE = 15; // Results per page
const selectedTab = ref(route.params.tab || 'all');
const query = ref(route.query.q || '');
const pages = ref({
  contacts: 1,
  conversations: 1,
  messages: 1,
  articles: 1,
  deals: 1,
  tasks: 1,
});

// Filtros básicos da busca avançada (contato/negócio/tarefa), lidos da
// URL para o link da busca já vir filtrado.
const ADVANCED_FILTER_KEYS = [
  'contact_field',
  'pipeline_id',
  'stage_id',
  'deal_status',
  'assignee_id',
  'task_status',
  'due_from',
  'due_to',
];
const advancedFilters = ref(
  Object.fromEntries(
    ADVANCED_FILTER_KEYS.map(key => [key, route.query[key] || ''])
  )
);
const hasAdvancedFilters = computed(() =>
  Object.values(advancedFilters.value).some(Boolean)
);

const contactRecords = useMapGetter('conversationSearch/getContactRecords');
const conversationRecords = useMapGetter(
  'conversationSearch/getConversationRecords'
);
const messageRecords = useMapGetter('conversationSearch/getMessageRecords');
const articleRecords = useMapGetter('conversationSearch/getArticleRecords');
const dealRecords = useMapGetter('conversationSearch/getDealRecords');
const taskRecords = useMapGetter('conversationSearch/getTaskRecords');
const advancedMeta = useMapGetter('conversationSearch/getAdvancedMeta');
const uiFlags = useMapGetter('conversationSearch/getUIFlags');

const addTypeToRecords = (records, type) =>
  records.value.map(item => ({ ...useCamelCase(item, { deep: true }), type }));

const mappedContacts = computed(() =>
  addTypeToRecords(contactRecords, 'contact')
);
const mappedConversations = computed(() =>
  addTypeToRecords(conversationRecords, 'conversation')
);
const mappedMessages = computed(() =>
  addTypeToRecords(messageRecords, 'message')
);
const mappedArticles = computed(() =>
  addTypeToRecords(articleRecords, 'article')
);
const mappedDeals = computed(() => addTypeToRecords(dealRecords, 'deal'));
const mappedTasks = computed(() => addTypeToRecords(taskRecords, 'task'));

const isSelectedTabAll = computed(() => selectedTab.value === 'all');

const searchResultSectionClass = computed(() => ({
  'mt-4': isSelectedTabAll.value,
  'mt-0.5': !isSelectedTabAll.value,
}));

const sliceRecordsIfAllTab = items =>
  isSelectedTabAll.value ? items.value.slice(0, 5) : items.value;

const contacts = computed(() => sliceRecordsIfAllTab(mappedContacts));
const conversations = computed(() => sliceRecordsIfAllTab(mappedConversations));
const messages = computed(() => sliceRecordsIfAllTab(mappedMessages));
const articles = computed(() => sliceRecordsIfAllTab(mappedArticles));
const deals = computed(() => sliceRecordsIfAllTab(mappedDeals));
const tasks = computed(() => sliceRecordsIfAllTab(mappedTasks));

const filterByTab = tab =>
  computed(() => selectedTab.value === tab || isSelectedTabAll.value);

const filterContacts = filterByTab('contacts');
const filterConversations = filterByTab('conversations');
const filterMessages = filterByTab('messages');
const filterArticles = filterByTab('articles');
const filterDeals = filterByTab('deals');
const filterTasks = filterByTab('tasks');

const { shouldShow, isFeatureFlagEnabled } = usePolicy();

const TABS_CONFIG = {
  all: {
    permissions: [
      CONTACT_PERMISSIONS,
      ...ROLES,
      ...CONVERSATION_PERMISSIONS,
      PORTAL_PERMISSIONS,
    ],
    count: () => null, // No count for all tab
  },
  contacts: {
    permissions: [...ROLES, CONTACT_PERMISSIONS],
    count: () =>
      advancedMeta.value.contacts?.total_count ?? mappedContacts.value.length,
  },
  deals: {
    permissions: [...ROLES],
    count: () =>
      advancedMeta.value.deals?.total_count ?? mappedDeals.value.length,
  },
  tasks: {
    permissions: [...ROLES],
    count: () =>
      advancedMeta.value.tasks?.total_count ?? mappedTasks.value.length,
  },
  conversations: {
    permissions: [...ROLES, ...CONVERSATION_PERMISSIONS],
    count: () => mappedConversations.value.length,
  },
  messages: {
    permissions: [...ROLES, ...CONVERSATION_PERMISSIONS],
    count: () => mappedMessages.value.length,
  },
  articles: {
    permissions: [...ROLES, PORTAL_PERMISSIONS],
    featureFlag: FEATURE_FLAGS.HELP_CENTER,
    count: () => mappedArticles.value.length,
  },
};

const tabs = computed(() => {
  return Object.entries(TABS_CONFIG)
    .map(([key, config]) => ({
      key,
      name: t(`SEARCH.TABS.${key.toUpperCase()}`),
      count: config.count(),
      showBadge: key !== 'all',
      permissions: config.permissions,
      featureFlag: config.featureFlag,
    }))
    .filter(config => {
      // why the double check, glad you asked.
      // Some features are marked as premium features, that means
      // the feature will be visible, but a Paywall will be shown instead
      // this works for pages and routes, but fails for UI elements like search here
      // so we explicitly check if the feature is enabled
      return (
        shouldShow(config.featureFlag, config.permissions, null) &&
        isFeatureFlagEnabled(config.featureFlag)
      );
    });
});

const totalSearchResultsCount = computed(() => {
  const permissionCounts = [
    {
      permissions: [...ROLES, CONTACT_PERMISSIONS],
      count: () => contacts.value.length,
    },
    {
      permissions: [...ROLES],
      count: () => deals.value.length + tasks.value.length,
    },
    {
      permissions: [...ROLES, ...CONVERSATION_PERMISSIONS],
      count: () => conversations.value.length + messages.value.length,
    },
    {
      permissions: [...ROLES, PORTAL_PERMISSIONS],
      featureFlag: FEATURE_FLAGS.HELP_CENTER,
      count: () => articles.value.length,
    },
  ];

  return permissionCounts
    .filter(config => {
      // why the double check, glad you asked.
      // Some features are marked as premium features, that means
      // the feature will be visible, but a Paywall will be shown instead
      // this works for pages and routes, but fails for UI elements like search here
      // so we explicitly check if the feature is enabled
      return (
        shouldShow(config.featureFlag, config.permissions, null) &&
        isFeatureFlagEnabled(config.featureFlag)
      );
    })
    .map(config => {
      return config.count();
    })
    .reduce((sum, count) => sum + count, 0);
});

const activeTabIndex = computed(() => {
  const index = tabs.value.findIndex(tab => tab.key === selectedTab.value);
  return index >= 0 ? index : 0;
});

const isFetchingAny = computed(() => {
  const { contact, message, conversation, article, advanced, isFetching } =
    uiFlags.value;
  return (
    isFetching ||
    contact.isFetching ||
    message.isFetching ||
    conversation.isFetching ||
    article.isFetching ||
    advanced?.isFetching
  );
});

const advancedHasError = computed(() => uiFlags.value.advanced?.hasError);

const showEmptySearchResults = computed(
  () =>
    totalSearchResultsCount.value === 0 &&
    isSelectedTabAll.value &&
    !isFetchingAny.value &&
    !advancedHasError.value &&
    (query.value || hasAdvancedFilters.value)
);

// Sem trava pela contagem geral: em "Todos os resultados" cada seção
// aparece pelo que ela mesma tem (ver showSection abaixo); a contagem
// geral zerada não pode esconder resultado que uma aba separada mostra.
const showSection = (records, isFetching) =>
  records.length > 0 || isFetching || !isSelectedTabAll.value;

const showLoadMore = computed(() => {
  if (isFetchingAny.value || selectedTab.value === 'all') return false;
  if (
    !query.value &&
    !['contacts', 'deals', 'tasks'].includes(selectedTab.value)
  )
    return false;

  const records = {
    contacts: mappedContacts.value,
    conversations: mappedConversations.value,
    messages: mappedMessages.value,
    articles: mappedArticles.value,
    deals: mappedDeals.value,
    tasks: mappedTasks.value,
  }[selectedTab.value];

  const total = advancedMeta.value[selectedTab.value]?.total_count;
  if (total !== undefined) return records.length < total;

  return (
    records?.length > 0 &&
    records.length === pages.value[selectedTab.value] * PER_PAGE
  );
});

const showViewMore = computed(() => ({
  // Hide view more button if the number of records is less than 5
  contacts: mappedContacts.value?.length > 5 && isSelectedTabAll.value,
  conversations:
    mappedConversations.value?.length > 5 && isSelectedTabAll.value,
  messages: mappedMessages.value?.length > 5 && isSelectedTabAll.value,
  articles: mappedArticles.value?.length > 5 && isSelectedTabAll.value,
  deals:
    (advancedMeta.value.deals?.total_count ?? mappedDeals.value?.length) > 5 &&
    isSelectedTabAll.value,
  tasks:
    (advancedMeta.value.tasks?.total_count ?? mappedTasks.value?.length) > 5 &&
    isSelectedTabAll.value,
}));

const filters = ref({
  from: null,
  in: null,
  dateRange: { type: null, from: null, to: null },
});

// Filtros recolhidos no símbolo de filtro; o numerozinho conta os
// ativos dos dois grupos (mensagens + contatos/negócios/tarefas).
const showFiltersPanel = ref(false);

const messageFilterCount = computed(() => {
  if (!isFeatureFlagEnabled(FEATURE_FLAGS.ADVANCED_SEARCH)) return 0;
  const { from, in: inboxId, dateRange } = filters.value;
  const hasDate = dateRange?.type || dateRange?.from || dateRange?.to;
  return (from ? 1 : 0) + (inboxId ? 1 : 0) + (hasDate ? 1 : 0);
});

const advancedFilterCount = computed(
  () => Object.values(advancedFilters.value).filter(Boolean).length
);

const activeFilterCount = computed(
  () => messageFilterCount.value + advancedFilterCount.value
);

const clearSearchResult = () => {
  pages.value = {
    contacts: 1,
    conversations: 1,
    messages: 1,
    articles: 1,
    deals: 1,
    tasks: 1,
  };
  store.dispatch('conversationSearch/clearSearchResults');
};

const buildSearchPayload = (basePayload = {}, searchType = 'message') => {
  const payload = { ...basePayload };

  // Only include filters if advanced search is enabled
  if (isFeatureFlagEnabled(FEATURE_FLAGS.ADVANCED_SEARCH)) {
    // Date filters apply to all search types
    if (filters.value.dateRange.from) {
      payload.since = filters.value.dateRange.from;
    }
    if (filters.value.dateRange.to) {
      payload.until = filters.value.dateRange.to;
    }

    // Only messages support 'from' and 'inboxId' filters
    if (['message', 'messages'].includes(searchType)) {
      if (filters.value.from) payload.from = filters.value.from;
      if (filters.value.in) payload.inboxId = filters.value.in;
    }
  }

  return payload;
};

const updateURL = () => {
  const params = {
    accountId: route.params.accountId,
    ...(selectedTab.value !== 'all' && { tab: selectedTab.value }),
  };

  const queryParams = {
    ...(query.value?.trim() && { q: query.value.trim() }),
    ...Object.fromEntries(
      Object.entries(advancedFilters.value).filter(([, value]) => value)
    ),
    ...generateURLParams(
      filters.value,
      isFeatureFlagEnabled(FEATURE_FLAGS.ADVANCED_SEARCH)
    ),
  };

  router.replace({ name: 'search', params, query: queryParams });
};

const onSearch = q => {
  query.value = q;
  clearSearchResult();
  updateURL();
  if (!q) {
    // Sem termo, a busca avançada lista os recentes (contatos,
    // negócios e tarefas) e respeita os filtros; conversa/mensagem/
    // artigo continuam precisando de termo.
    store.dispatch('conversationSearch/advancedSearch', {
      q: '',
      ...advancedFilters.value,
    });
    return;
  }
  useTrack(CONVERSATION_EVENTS.SEARCH_CONVERSATION);

  const searchPayload = buildSearchPayload({ q, page: 1 });
  store.dispatch('conversationSearch/fullSearch', {
    ...searchPayload,
    advancedFilters: advancedFilters.value,
  });
};

const onAdvancedFilterChange = () => {
  // Filtro só mexe em contato/negócio/tarefa: não refaz a busca de
  // conversa/mensagem/artigo à toa.
  pages.value.contacts = 1;
  pages.value.deals = 1;
  pages.value.tasks = 1;
  updateURL();
  retryAdvancedSearch();
};

const retryAdvancedSearch = () => {
  store.dispatch('conversationSearch/advancedSearch', {
    q: query.value,
    ...advancedFilters.value,
  });
};

const onFilterChange = () => {
  onSearch(query.value);
};

const clearAllFilters = () => {
  filters.value = {
    from: null,
    in: null,
    dateRange: { type: null, from: null, to: null },
  };
  advancedFilters.value = Object.fromEntries(
    ADVANCED_FILTER_KEYS.map(key => [key, ''])
  );
  onSearch(query.value);
};

const onBack = () => {
  if (window.history.length > 2) {
    router.go(-1);
  } else {
    router.push({ name: 'home' });
  }
  clearSearchResult();
};

const loadMore = () => {
  const SEARCH_ACTIONS = {
    conversations: 'conversationSearch/conversationSearch',
    messages: 'conversationSearch/messageSearch',
    articles: 'conversationSearch/articleSearch',
  };

  if (uiFlags.value.isFetching || selectedTab.value === 'all') return;

  const tab = selectedTab.value;
  pages.value[tab] += 1;

  if (['contacts', 'deals', 'tasks'].includes(tab)) {
    store.dispatch('conversationSearch/advancedSearch', {
      q: query.value,
      page: pages.value[tab],
      type: tab,
      ...advancedFilters.value,
    });
    return;
  }

  const payload = buildSearchPayload(
    { q: query.value, page: pages.value[tab] },
    tab
  );

  store.dispatch(SEARCH_ACTIONS[tab], payload);
};

const onTabChange = tab => {
  selectedTab.value = tab;
  updateURL();
};

onMounted(() => {
  store.dispatch('conversationSearch/clearSearchResults');
  store.dispatch('agents/get');
  if (!store.getters['kanban/getPipelines']?.length) {
    store.dispatch('kanban/getPipelines').catch(() => {});
  }
});

// Wait for the account before restoring URL filters: the ADVANCED_SEARCH flag
// derives from account.features (loaded async), and reading it too early strips
// the filter params from the URL. `immediate` covers the already-loaded case.
watch(
  () => currentAccount.value?.id,
  id => {
    if (!id) return;
    filters.value = parseURLParams(
      route.query,
      isFeatureFlagEnabled(FEATURE_FLAGS.ADVANCED_SEARCH)
    );
    onSearch(route.query.q || '');
  },
  { immediate: true }
);

onUnmounted(() => {
  query.value = '';
  store.dispatch('conversationSearch/clearSearchResults');
});
</script>

<template>
  <div class="flex flex-col w-full h-full bg-n-surface-1">
    <div class="flex w-full p-4">
      <NextButton
        :label="t('GENERAL_SETTINGS.BACK')"
        icon="i-lucide-chevron-left"
        faded
        primary
        sm
        @click="onBack"
      />
    </div>
    <section class="flex flex-col flex-grow w-full h-full overflow-hidden">
      <div class="w-full max-w-5xl mx-auto z-30">
        <div class="flex flex-col w-full px-4">
          <SearchHeader :initial-query="query" @search="onSearch" />
          <div class="flex items-center gap-2">
            <SearchTabs
              :tabs="tabs"
              :selected-tab="activeTabIndex"
              class="flex-1 min-w-0"
              @tab-change="onTabChange"
            />
            <button
              type="button"
              v-tooltip.top-end="t('SEARCH.FILTERS.TITLE')"
              :aria-label="t('SEARCH.FILTERS.TITLE')"
              :aria-expanded="showFiltersPanel"
              class="relative mt-3 grid size-9 shrink-0 place-content-center rounded-lg text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12"
              :class="{ 'bg-n-alpha-1 text-n-slate-12': showFiltersPanel }"
              @click="showFiltersPanel = !showFiltersPanel"
            >
              <span class="i-lucide-list-filter size-5" />
              <span
                v-if="activeFilterCount"
                class="absolute -top-1 -right-1 grid min-w-4 h-4 place-content-center rounded-full bg-n-brand px-0.5 text-[10px] font-semibold text-white"
              >
                {{ activeFilterCount }}
              </span>
            </button>
          </div>
          <div
            v-if="showFiltersPanel"
            class="mb-3 rounded-xl border border-n-weak bg-n-solid-1 p-3"
          >
            <p
              v-if="!activeFilterCount"
              class="m-0 mb-2 text-sm font-medium text-n-slate-12"
            >
              {{ t('SEARCH.FILTERS.ALL') }}
            </p>
            <Policy
              :permissions="ROLES"
              :installation-types="[
                INSTALLATION_TYPES.ENTERPRISE,
                INSTALLATION_TYPES.CLOUD,
              ]"
              :feature-flag="FEATURE_FLAGS.ADVANCED_SEARCH"
              class="w-full"
            >
              <h4 class="m-0 mb-1 text-xs font-semibold uppercase tracking-wide text-n-slate-11">
                {{ t('SEARCH.TABS.MESSAGES') }}
              </h4>
              <SearchFilters
                v-model="filters"
                hide-clear
                @update-filters="onFilterChange"
              />
            </Policy>
            <template
              v-if="['all', 'contacts', 'deals', 'tasks'].includes(selectedTab)"
            >
              <h4 class="m-0 mt-2 mb-1 text-xs font-semibold uppercase tracking-wide text-n-slate-11">
                {{ t('SEARCH.FILTERS.GROUP_ADVANCED') }}
              </h4>
              <SearchAdvancedFilters
                v-model:filters="advancedFilters"
                :tab="selectedTab"
                hide-clear
                @change="onAdvancedFilterChange"
              />
            </template>
            <div v-if="activeFilterCount" class="flex justify-end pt-1">
              <NextButton
                :label="t('SEARCH.ADVANCED.CLEAR_FILTERS')"
                icon="i-lucide-x"
                slate
                sm
                faded
                @click="clearAllFilters"
              />
            </div>
          </div>
          <p
            v-if="!query && isSelectedTabAll"
            class="m-0 pb-2 text-sm text-n-slate-11"
          >
            {{ t('SEARCH.ADVANCED.RECENT_HINT') }}
          </p>
        </div>
      </div>
      <div class="flex-grow w-full h-full overflow-y-auto">
        <div class="w-full max-w-5xl mx-auto px-4 pb-6">
          <div
            v-if="advancedHasError"
            class="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-n-ruby-2 px-4 py-3 mb-4"
            role="alert"
          >
            <p class="m-0 text-sm text-n-ruby-11">
              {{ t('SEARCH.ADVANCED.ERROR') }}
            </p>
            <NextButton
              :label="t('SEARCH.ADVANCED.RETRY')"
              icon="i-lucide-refresh-cw"
              slate
              sm
              outline
              @click="retryAdvancedSearch"
            />
          </div>
          <div>
            <Policy
              :permissions="[...ROLES, CONTACT_PERMISSIONS]"
              class="flex flex-col justify-center"
            >
              <SearchResultContactsList
                v-if="filterContacts && showSection(contacts, uiFlags.contact.isFetching)"
                :is-fetching="uiFlags.contact.isFetching"
                :contacts="contacts"
                :query="query"
                :show-title="isSelectedTabAll"
                class="mt-0.5"
              />
              <NextButton
                v-if="showViewMore.contacts"
                :label="t(`SEARCH.VIEW_MORE`)"
                icon="i-lucide-eye"
                slate
                sm
                outline
                @click="selectedTab = 'contacts'"
              />
            </Policy>

            <Policy
              :permissions="[...ROLES]"
              class="flex flex-col justify-center"
            >
              <SearchResultDealsList
                v-if="filterDeals && showSection(deals, uiFlags.advanced.isFetching)"
                :is-fetching="uiFlags.advanced.isFetching"
                :deals="deals"
                :query="query"
                :show-title="isSelectedTabAll"
                :class="searchResultSectionClass"
              />
              <NextButton
                v-if="showViewMore.deals"
                :label="t(`SEARCH.VIEW_MORE`)"
                icon="i-lucide-eye"
                slate
                sm
                outline
                @click="selectedTab = 'deals'"
              />
              <SearchResultTasksList
                v-if="filterTasks && showSection(tasks, uiFlags.advanced.isFetching)"
                :is-fetching="uiFlags.advanced.isFetching"
                :tasks="tasks"
                :query="query"
                :show-title="isSelectedTabAll"
                :class="searchResultSectionClass"
              />
              <NextButton
                v-if="showViewMore.tasks"
                :label="t(`SEARCH.VIEW_MORE`)"
                icon="i-lucide-eye"
                slate
                sm
                outline
                @click="selectedTab = 'tasks'"
              />
            </Policy>

            <Policy
              :permissions="[...ROLES, ...CONVERSATION_PERMISSIONS]"
              class="flex flex-col justify-center"
            >
              <SearchResultConversationsList
                v-if="filterConversations && query && showSection(conversations, uiFlags.conversation.isFetching)"
                :is-fetching="uiFlags.conversation.isFetching"
                :conversations="conversations"
                :query="query"
                :show-title="isSelectedTabAll"
                :class="searchResultSectionClass"
              />
              <NextButton
                v-if="showViewMore.conversations"
                :label="t(`SEARCH.VIEW_MORE`)"
                icon="i-lucide-eye"
                slate
                sm
                outline
                @click="selectedTab = 'conversations'"
              />
            </Policy>

            <Policy
              :permissions="[...ROLES, ...CONVERSATION_PERMISSIONS]"
              class="flex flex-col justify-center"
            >
              <SearchResultMessagesList
                v-if="filterMessages && query && showSection(messages, uiFlags.message.isFetching)"
                :is-fetching="uiFlags.message.isFetching"
                :messages="messages"
                :query="query"
                :show-title="isSelectedTabAll"
                :class="searchResultSectionClass"
              />
              <NextButton
                v-if="showViewMore.messages"
                :label="t(`SEARCH.VIEW_MORE`)"
                icon="i-lucide-eye"
                slate
                sm
                outline
                @click="selectedTab = 'messages'"
              />
            </Policy>

            <Policy
              v-if="isFeatureFlagEnabled(FEATURE_FLAGS.HELP_CENTER)"
              :permissions="[...ROLES, PORTAL_PERMISSIONS]"
              :feature-flag="FEATURE_FLAGS.HELP_CENTER"
              class="flex flex-col justify-center"
            >
              <SearchResultArticlesList
                v-if="filterArticles && query && showSection(articles, uiFlags.article.isFetching)"
                :is-fetching="uiFlags.article.isFetching"
                :articles="articles"
                :query="query"
                :show-title="isSelectedTabAll"
                :class="searchResultSectionClass"
              />
              <NextButton
                v-if="showViewMore.articles"
                :label="t(`SEARCH.VIEW_MORE`)"
                icon="i-lucide-eye"
                slate
                sm
                outline
                @click="selectedTab = 'articles'"
              />
            </Policy>

            <div v-if="showLoadMore" class="flex justify-center mt-3 mb-6">
              <NextButton
                v-if="!isSelectedTabAll"
                :label="t(`SEARCH.LOAD_MORE`)"
                icon="i-lucide-cloud-download"
                slate
                sm
                faded
                @click="loadMore"
              />
            </div>
          </div>
          <div
            v-if="showEmptySearchResults"
            class="flex flex-col items-center justify-center px-4 py-6 mt-8 rounded-md"
          >
            <fluent-icon icon="info" size="16px" class="text-n-slate-11" />
            <p class="m-2 text-center text-n-slate-11">
              {{
                query
                  ? t('SEARCH.EMPTY_STATE_FULL', { query })
                  : t('SEARCH.ADVANCED.EMPTY_FILTERED')
              }}
            </p>
          </div>
          <div
            v-else-if="!query && !totalSearchResultsCount && !isFetchingAny"
            class="flex flex-col items-center justify-center px-4 py-6 mt-8 text-center rounded-md"
          >
            <p class="text-center margin-bottom-0">
              <fluent-icon icon="search" size="24px" class="text-n-slate-11" />
            </p>
            <p class="m-2 text-center text-n-slate-11">
              {{ t('SEARCH.EMPTY_STATE_DEFAULT') }}
            </p>
          </div>
        </div>
      </div>
    </section>
  </div>
</template>
