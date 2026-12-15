<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import GlobalSearchButton from 'dashboard/components-next/search/GlobalSearchButton.vue';
import DealDrawer from '../components/DealDrawer.vue';

const { t } = useI18n();
const store = useStore();

const schedules = computed(() => store.getters['kanban/getSchedules']);
const uiFlags = computed(() => store.getters['kanban/getUIFlags']);
const dealTasks = computed(() => schedules.value.deal_tasks || []);
const conversationMessages = computed(
  () => schedules.value.conversation_messages || []
);

const statusFilter = ref('pending');
const search = ref('');
const confirmDialogRef = ref(null);
const confirmAction = ref(null);
const confirmTitle = ref('');
const confirmDescription = ref('');
const confirmButtonLabel = ref('');
const showDealDrawer = ref(false);
const hasLoadedOnce = ref(false);
const drawerDealId = ref(null);
const drawerPipelineId = ref(null);

const drawerStages = computed(() =>
  drawerPipelineId.value
    ? store.getters['kanban/getStages'](drawerPipelineId.value)
    : []
);
const drawerCustomFieldDefinitions = computed(() =>
  drawerPipelineId.value
    ? store.getters['kanban/getCustomFieldDefinitions'](
        drawerPipelineId.value
      )
    : []
);

let searchTimer = null;

const loadSchedules = async () => {
  const params = { status: statusFilter.value };
  if (search.value.trim()) params.q = search.value.trim();
  await store.dispatch('kanban/getSchedules', params);
  hasLoadedOnce.value = true;
};

const onSearchInput = () => {
  clearTimeout(searchTimer);
  searchTimer = setTimeout(loadSchedules, 400);
};

const setStatusFilter = status => {
  statusFilter.value = status;
  loadSchedules();
};

const filterButtonClass = target =>
  statusFilter.value === target
    ? 'bg-woot-500 px-3 py-2 text-sm font-medium text-white'
    : 'bg-white px-3 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700';

const formatDateTime = value => new Date(value).toLocaleString('pt-BR');

const messagePreview = message =>
  message.content || message.messages?.[0]?.content || '';

const messageStatusLabel = message => {
  if (message.status === 'sent') return t('KANBAN.SCHEDULES_SENT');
  if (message.status === 'cancelled')
    return t('KANBAN.SCHEDULES_CANCELLED');
  if (message.status === 'failed') return t('KANBAN.SCHEDULES_FAILED');
  return t('KANBAN.SCHEDULES_PENDING');
};

const messageStatusClass = message => {
  if (message.status === 'sent') return 'bg-green-100 text-green-800 dark:bg-green-900/60 dark:text-green-200';
  if (message.status === 'cancelled') return 'bg-slate-100 text-slate-700 dark:bg-slate-700 dark:text-slate-200';
  if (message.status === 'failed') return 'bg-red-100 text-red-800 dark:bg-red-900/60 dark:text-red-200';
  return 'bg-blue-100 text-blue-800 dark:bg-blue-900/60 dark:text-blue-200';
};

const openDeal = async task => {
  drawerPipelineId.value = task.deal.pipeline_id;
  // Só o negócio clicado, não o funil inteiro.
  await store.dispatch('kanban/refreshDeal', task.deal.id);
  drawerDealId.value = task.deal.id;
  showDealDrawer.value = true;
};

const onDrawerClose = () => {
  showDealDrawer.value = false;
  drawerDealId.value = null;
  drawerPipelineId.value = null;
};

const onDrawerSaved = () => {
  // A gaveta já atualizou o negócio; a lista de agendamentos pode ter
  // tarefa nova/alterada, então recarrega só ela (sem os funis).
  loadSchedules();
};

const requestConfirm = (action, title, description, buttonLabel) => {
  confirmAction.value = action;
  confirmTitle.value = title;
  confirmDescription.value = description;
  confirmButtonLabel.value = buttonLabel;
  confirmDialogRef.value?.open?.();
};

const onConfirmDialog = async () => {
  const action = confirmAction.value;
  confirmAction.value = null;
  if (action) {
    await action();
    confirmDialogRef.value?.close?.();
  }
};

const markTaskDone = async task => {
  try {
    await store.dispatch('kanban/updateDealEvent', {
      dealId: task.deal_id,
      id: task.id,
      done: true,
    });
    // A mutação já marcou a tarefa; no filtro de pendentes ela sai da
    // lista na tela, sem recarregar tudo.
    if (statusFilter.value === 'pending') {
      store.commit('SET_KANBAN_SCHEDULES', {
        ...schedules.value,
        deal_tasks: dealTasks.value.filter(item => item.id !== task.id),
      });
    }
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const requestDeleteTask = task => {
  requestConfirm(
    async () => {
      try {
        await store.dispatch('kanban/deleteDealEvent', {
          dealId: task.deal_id,
          id: task.id,
        });
      } catch (error) {
        useAlert(t('KANBAN.API.ERROR'));
      }
    },
    t('KANBAN.DELETE'),
    task.title,
    t('KANBAN.DELETE')
  );
};

const requestCancelMessage = message => {
  requestConfirm(
    async () => {
      try {
        await store.dispatch('kanban/cancelScheduledMessage', {
          id: message.id,
          params: {
            status: statusFilter.value,
            ...(search.value.trim() ? { q: search.value.trim() } : {}),
          },
        });
      } catch (error) {
        useAlert(t('KANBAN.API.ERROR'));
      }
    },
    t('KANBAN.SCHEDULES_CANCEL'),
    messagePreview(message),
    t('KANBAN.SCHEDULES_CANCEL')
  );
};

onMounted(async () => {
  if (store.getters['kanban/getPipelines'].length === 0) {
    await store.dispatch('kanban/getPipelines');
  }
  loadSchedules();
});
</script>

<template>
  <div class="flex h-full flex-col overflow-hidden">
    <div
      class="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200 px-4 py-3 dark:border-slate-700"
    >
      <h1 class="text-xl font-semibold text-slate-900 dark:text-white">
        {{ t('KANBAN.SCHEDULES') }}
      </h1>
      <div class="flex flex-wrap items-center gap-2">
        <GlobalSearchButton
          button-class="grid size-10 shrink-0 place-content-center rounded-lg border border-slate-300 bg-white text-slate-500 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-300 dark:hover:bg-slate-700"
        />
        <Input
          v-model="search"
          class="w-64 max-w-full"
          :placeholder="t('KANBAN.SCHEDULES_SEARCH_PLACEHOLDER')"
          @input="onSearchInput"
        />
        <div class="flex max-w-full overflow-x-auto rounded-lg border border-slate-300 dark:border-slate-600">
          <button
            type="button"
            :class="filterButtonClass('pending')"
            @click="setStatusFilter('pending')"
          >
            {{ t('KANBAN.SCHEDULES_PENDING') }}
          </button>
          <button
            type="button"
            :class="filterButtonClass('overdue')"
            @click="setStatusFilter('overdue')"
          >
            {{ t('KANBAN.SCHEDULES_OVERDUE') }}
          </button>
          <button
            type="button"
            :class="filterButtonClass('done')"
            @click="setStatusFilter('done')"
          >
            {{ t('KANBAN.SCHEDULES_DONE') }}
          </button>
        </div>
      </div>
    </div>

    <div
      v-if="uiFlags.isFetching && !hasLoadedOnce"
      class="flex flex-1 items-center justify-center"
    >
      <Spinner />
    </div>
    <div v-else class="flex-1 overflow-y-auto px-4 py-4">
      <section>
        <h2 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.SCHEDULES_DEAL') }}
        </h2>
        <ul v-if="dealTasks.length > 0" class="mt-2 flex flex-col gap-2">
          <li
            v-for="task in dealTasks"
            :key="task.id"
            class="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-slate-200 px-3 py-2 text-sm dark:border-slate-700"
          >
            <div class="min-w-0">
              <p class="font-medium text-slate-900 dark:text-slate-100">
                {{ task.title }}
                <span
                  class="ml-1 rounded-full px-2 py-0.5 text-xs font-medium"
                  :class="
                    task.schedule_type === 'message'
                      ? 'bg-blue-100 text-blue-800 dark:bg-blue-900/60 dark:text-blue-200'
                      : 'bg-slate-100 text-slate-700 dark:bg-slate-700 dark:text-slate-200'
                  "
                >
                  {{
                    task.schedule_type === 'message'
                      ? t('KANBAN.TASK_TYPE_MESSAGE')
                      : t('KANBAN.SCHEDULES_REMINDER')
                  }}
                </span>
              </p>
              <p
                v-if="task.message_content"
                class="mt-0.5 truncate text-slate-500 dark:text-slate-400"
              >
                {{ task.message_content }}
              </p>
              <p class="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
                <span :class="task.overdue ? 'font-medium text-red-600' : ''">
                  {{ formatDateTime(task.scheduled_at) }}
                </span>
                ·
                <button
                  type="button"
                  class="font-medium text-woot-600 hover:underline"
                  @click="openDeal(task)"
                >
                  {{ task.deal.name }}
                </button>
                · {{ task.contact.name }} · {{ task.deal.stage_name }}
              </p>
            </div>
            <span class="flex shrink-0 gap-2">
              <button
                v-if="!task.done"
                type="button"
                class="text-xs font-medium text-green-600 hover:underline"
                @click="markTaskDone(task)"
              >
                {{ t('KANBAN.MARK_AS_DONE') }}
              </button>
              <router-link
                v-if="task.deal.conversation?.display_id"
                :to="{
                  name: 'inbox_conversation',
                  params: {
                    conversation_id: task.deal.conversation.display_id,
                  },
                }"
                class="text-xs font-medium text-slate-600 hover:underline dark:text-slate-300"
              >
                {{ t('KANBAN.OPEN_CONVERSATION') }}
              </router-link>
              <button
                type="button"
                class="text-xs font-medium text-red-600 hover:underline"
                @click="requestDeleteTask(task)"
              >
                {{ t('KANBAN.DELETE') }}
              </button>
            </span>
          </li>
        </ul>
        <p v-else class="mt-2 text-sm text-slate-400 dark:text-slate-500">
          {{ t('KANBAN.SCHEDULES_NO_DEAL_TASKS') }}
        </p>
      </section>

      <section class="mt-6">
        <h2 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.SCHEDULES_CONVERSATION') }}
        </h2>
        <ul
          v-if="conversationMessages.length > 0"
          class="mt-2 flex flex-col gap-2"
        >
          <li
            v-for="message in conversationMessages"
            :key="message.id"
            class="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-slate-200 px-3 py-2 text-sm dark:border-slate-700"
          >
            <div class="min-w-0">
              <p class="truncate font-medium text-slate-900 dark:text-slate-100">
                {{ messagePreview(message) }}
                <span
                  class="ml-1 rounded-full px-2 py-0.5 text-xs font-medium"
                  :class="messageStatusClass(message)"
                >
                  {{ messageStatusLabel(message) }}
                </span>
              </p>
              <p class="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
                {{ formatDateTime(message.scheduled_at) }} ·
                {{ message.contact?.name || '' }} ·
                {{ message.sender?.name || '' }}
              </p>
            </div>
            <span class="flex shrink-0 gap-2">
              <router-link
                :to="{
                  name: 'inbox_conversation',
                  params: { conversation_id: message.conversation_id },
                }"
                class="text-xs font-medium text-slate-600 hover:underline dark:text-slate-300"
              >
                {{ t('KANBAN.OPEN_CONVERSATION') }}
              </router-link>
              <button
                v-if="message.status === 'scheduled' && message.can_manage"
                type="button"
                class="text-xs font-medium text-red-600 hover:underline"
                @click="requestCancelMessage(message)"
              >
                {{ t('KANBAN.SCHEDULES_CANCEL') }}
              </button>
            </span>
          </li>
        </ul>
        <p v-else class="mt-2 text-sm text-slate-400 dark:text-slate-500">
          {{ t('KANBAN.SCHEDULES_NO_CONVERSATION_MESSAGES') }}
        </p>
      </section>
    </div>

    <DealDrawer
      v-if="showDealDrawer && drawerDealId"
      :deal-id="drawerDealId"
      :stages="drawerStages"
      :pipeline-id="drawerPipelineId"
      :custom-field-definitions="drawerCustomFieldDefinitions"
      @close="onDrawerClose"
      @saved="onDrawerSaved"
    />
    <Dialog
      ref="confirmDialogRef"
      type="alert"
      :title="confirmTitle"
      :description="confirmDescription"
      :confirm-button-label="confirmButtonLabel"
      @confirm="onConfirmDialog"
    />
  </div>
</template>
