<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import CardActionRail from './CardActionRail.vue';
import CardNotes from './CardNotes.vue';

// Gavetinha da conversa, a mesma no Leads e na lista de Conversas:
// mesmas ações do menu de botão direito, sem tirar esse menu de lá.
// Prioridade/etiqueta/agente/time abrem painelzinho com os nomes
// escritos, por cima do card, sem sair fora da tela.
const props = defineProps({
  conversation: {
    type: Object,
    required: true,
  },
  accountLabels: {
    type: Array,
    default: () => [],
  },
  // Na lista de Conversas, adiar abre o menu de prazos de sempre
  // (ninja); no Leads, quem chama trata o evento 'snooze'.
  snoozeViaNinja: {
    type: Boolean,
    default: false,
  },
  // Notas dentro da gavetinha: só a lista de Conversas passa o
  // contato (lá o bloquinho solto estendia a linha do card). No
  // Leads o bloquinho continua na frente do card, sem duplicar
  // aqui dentro. Grupo não tem contato único: vem null, sem notas.
  notesContactId: {
    type: [String, Number],
    default: null,
  },
  // No Leads a etiqueta da conversa se chama etiqueta do lead
  // (mesmo dado, nome mais profissional); em Conversas fica o
  // nome de sempre.
  leadContext: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['conversation-updated', 'snooze', 'deleted']);

const { t } = useI18n();
const store = useStore();

const teams = useMapGetter('teams/getTeams');
const storeLabels = useMapGetter('labels/getLabels');
const assignableAgentsGetter = useMapGetter(
  'inboxAssignableAgents/getAssignableAgents'
);
const assignableAgents = computed(() =>
  assignableAgentsGetter.value(props.conversation.inbox_id)
);
const currentUser = useMapGetter('getCurrentUser');
const currentAccountId = useMapGetter('getCurrentAccountId');
const isAdmin = computed(
  () =>
    currentUser.value?.accounts?.find(
      account => account.id === currentAccountId.value
    )?.role === 'administrator'
);
const labels = computed(() =>
  props.accountLabels.length ? props.accountLabels : storeLabels.value || []
);
const panel = ref(null); // priority | label | agent | team | notes
const busy = ref(false);

const actions = computed(() => {
  const status = props.conversation.status;
  const list = [
    (props.conversation.unread_count || 0) > 0
      ? {
          key: 'mark-read',
          icon: 'i-lucide-mail-open',
          label: t('CONVERSATION.CARD_CONTEXT_MENU.MARK_AS_READ'),
          colorClass: 'text-sky-600 dark:text-sky-300',
        }
      : {
          key: 'mark-unread',
          icon: 'i-lucide-mail',
          label: t('CONVERSATION.CARD_CONTEXT_MENU.MARK_AS_UNREAD'),
          colorClass: 'text-sky-600 dark:text-sky-300',
        },
  ];
  list.push(
    status !== 'resolved'
      ? {
          key: 'resolve',
          icon: 'i-lucide-circle-check',
          label: t('CONVERSATION.CARD_CONTEXT_MENU.RESOLVED'),
          colorClass: 'text-green-700 dark:text-green-300',
        }
      : {
          key: 'reopen',
          icon: 'i-lucide-rotate-ccw',
          label: t('CONVERSATION.CARD_CONTEXT_MENU.REOPEN'),
          colorClass: 'text-green-700 dark:text-green-300',
        }
  );
  if (status !== 'pending') {
    list.push({
      key: 'pending',
      icon: 'i-lucide-clock',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.PENDING'),
      colorClass: 'text-amber-600 dark:text-amber-300',
    });
  }
  if (status === 'open') {
    list.push({
      key: 'snooze',
      icon: 'i-lucide-alarm-clock',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.SNOOZE.TITLE'),
      colorClass: 'text-indigo-500 dark:text-indigo-300',
    });
  }
  list.push(
    {
      key: 'priority',
      icon: 'i-lucide-flag',
      label: t('CONVERSATION.PRIORITY.TITLE'),
      colorClass: 'text-rose-500 dark:text-rose-300',
    },
    {
      key: 'label',
      icon: 'i-lucide-tag',
      label: props.leadContext
        ? t('KANBAN.LEAD_LABEL_ASSIGN')
        : t('CONVERSATION.CARD_CONTEXT_MENU.ASSIGN_LABEL'),
      colorClass: 'text-violet-500 dark:text-violet-300',
    },
    {
      key: 'agent',
      icon: 'i-lucide-user-round-plus',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.ASSIGN_AGENT'),
      colorClass: 'text-teal-600 dark:text-teal-300',
    },
    {
      key: 'team',
      icon: 'i-lucide-users-round',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.ASSIGN_TEAM'),
      colorClass: 'text-blue-500 dark:text-blue-300',
    }
  );
  if (props.notesContactId) {
    // Mesmo símbolo bonito do bloquinho dos Leads/Negócios.
    list.push({
      key: 'notes',
      icon: 'i-lucide-notebook-pen',
      label: t('KANBAN.NOTES'),
      colorClass: 'text-amber-600 dark:text-amber-300',
    });
  }
  if (isAdmin.value) {
    list.push({
      key: 'delete',
      icon: 'i-lucide-trash-2',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.DELETE'),
      colorClass: 'text-red-600 dark:text-red-300',
    });
  }
  return list;
});

const priorityOptions = computed(() =>
  ['urgent', 'high', 'medium', 'low', null].map(value => ({
    value,
    label: t(
      `CONVERSATION.PRIORITY.OPTIONS.${(value || 'none').toUpperCase()}`
    ),
  }))
);

const runAction = async (action, changes) => {
  if (busy.value) return;
  busy.value = true;
  try {
    await action();
    panel.value = null;
    if (changes) {
      emit('conversation-updated', {
        id: props.conversation.id,
        ...changes,
      });
    }
  } catch {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    busy.value = false;
  }
};

const setStatus = status =>
  runAction(
    () =>
      store.dispatch('toggleStatus', {
        conversationId: props.conversation.id,
        status,
      }),
    {
      status,
      lead_column_id: null,
      ...(status === 'resolved' ? { waiting_since: 0 } : {}),
    }
  );

const onAction = async key => {
  if (['priority', 'label', 'agent', 'team', 'notes'].includes(key)) {
    panel.value = panel.value === key ? null : key;
    if (key === 'agent') {
      store
        .dispatch('inboxAssignableAgents/fetch', [props.conversation.inbox_id])
        .catch(() => {});
    }
    if (key === 'team' && !teams.value?.length) {
      store.dispatch('teams/get').catch(() => {});
    }
    if (key === 'label' && !labels.value.length) {
      store.dispatch('labels/get').catch(() => {});
    }
    return;
  }
  panel.value = null;
  if (key === 'mark-read') {
    runAction(
      () => store.dispatch('markMessagesRead', { id: props.conversation.id }),
      { unread_count: 0 }
    );
  } else if (key === 'mark-unread') {
    runAction(
      () =>
        store.dispatch('markMessagesUnread', { id: props.conversation.id }),
      { unread_count: Math.max(props.conversation.unread_count || 0, 1) }
    );
  } else if (key === 'resolve') {
    setStatus('resolved');
  } else if (key === 'reopen') {
    setStatus('open');
  } else if (key === 'pending') {
    setStatus('pending');
  } else if (key === 'snooze') {
    if (props.snoozeViaNinja) {
      await store.dispatch('setContextMenuChatId', props.conversation.id);
      document
        .querySelector('ninja-keys')
        ?.open({ parent: 'snooze_conversation' });
    } else {
      emit('snooze', props.conversation);
    }
  } else if (key === 'delete') {
    // eslint-disable-next-line no-alert
    if (!window.confirm(t('CONVERSATION.DELETE_CONVERSATION.DESCRIPTION')))
      return;
    runAction(async () => {
      await store.dispatch('deleteConversation', props.conversation.id);
      emit('deleted', props.conversation);
      useAlert(t('CONVERSATION.SUCCESS_DELETE_CONVERSATION'));
    });
  }
};

const onPickPriority = value =>
  runAction(
    () =>
      store.dispatch('assignPriority', {
        conversationId: props.conversation.id,
        priority: value,
      }),
    { priority: value }
  );

const onToggleLabel = label => {
  const assigned = (props.conversation.labels || []).includes(label.title);
  runAction(
    () =>
      store.dispatch('bulkActions/process', {
        type: 'Conversation',
        ids: [props.conversation.id],
        labels: assigned
          ? { remove: [label.title] }
          : { add: [label.title] },
      }),
    {
      labels: assigned
        ? (props.conversation.labels || []).filter(
            item => item !== label.title
          )
        : [...(props.conversation.labels || []), label.title],
    }
  );
};

const onPickAgent = agent =>
  runAction(
    () =>
      store.dispatch('assignAgent', {
        conversationId: props.conversation.id,
        agentId: agent?.id || null,
        assigneeType: 'User',
      }),
    {
      meta: {
        ...props.conversation.meta,
        assignee: agent ? { id: agent.id, name: agent.name } : null,
      },
    }
  );

const onPickTeam = team =>
  runAction(
    () =>
      store.dispatch('assignTeam', {
        conversationId: props.conversation.id,
        teamId: team?.id || null,
      }),
    {
      meta: {
        ...props.conversation.meta,
        team: team ? { id: team.id, name: team.name } : null,
      },
    }
  );
</script>

<template>
  <CardActionRail :actions="actions" @action="onAction" />
  <div
    v-if="panel"
    class="leads-no-drag absolute right-1 top-1/2 z-40 mt-6 flex max-w-[calc(100%-0.5rem)] flex-col gap-0.5 overflow-y-auto rounded-lg border border-slate-200 bg-white p-1.5 shadow-xl dark:border-slate-700 dark:bg-slate-900"
    :class="panel === 'notes' ? 'max-h-96 w-72' : 'max-h-48 w-56'"
    @click.stop
    @mousedown.stop
    @pointerdown.stop
    @touchstart.stop
  >
    <!-- Notas do contato dentro da gavetinha: mesma nota dos
      Leads/Negócios, painel embutido sem botão próprio. -->
    <CardNotes
      v-if="panel === 'notes'"
      embedded
      :contact-id="notesContactId"
      @close="panel = null"
    />
    <template v-else-if="panel === 'priority'">
      <button
        v-for="option in priorityOptions"
        :key="option.value || 'none'"
        type="button"
        class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-slate-50 disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
        :disabled="busy"
        @click.stop="onPickPriority(option.value)"
      >
        <span class="i-lucide-flag shrink-0 text-base text-rose-500 dark:text-rose-300" />
        <span class="flex-1">{{ option.label }}</span>
        <span
          v-if="(conversation.priority || null) === option.value"
          class="i-lucide-check shrink-0 text-base text-green-700 dark:text-green-300"
        />
      </button>
    </template>
    <template v-else-if="panel === 'label'">
      <button
        v-for="label in labels"
        :key="label.id"
        type="button"
        class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-slate-50 disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
        :disabled="busy"
        @click.stop="onToggleLabel(label)"
      >
        <!-- Cor da etiqueta vem do dado. -->
        <span
          class="size-2.5 shrink-0 rounded-full"
          :style="{ backgroundColor: label.color }"
        />
        <span class="flex-1 truncate">{{ label.title }}</span>
        <span
          v-if="(conversation.labels || []).includes(label.title)"
          class="i-lucide-check shrink-0 text-base text-green-700 dark:text-green-300"
        />
      </button>
    </template>
    <template v-else-if="panel === 'agent'">
      <button
        type="button"
        class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-slate-50 disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
        :disabled="busy"
        @click.stop="onPickAgent(null)"
      >
        <span class="i-lucide-user-round-x shrink-0 text-base text-n-slate-11" />
        {{ t('KANBAN.CONVERSATION_KANBAN_NO_ASSIGNEE') }}
      </button>
      <button
        v-for="agent in assignableAgents"
        :key="agent.id"
        type="button"
        class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-slate-50 disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
        :disabled="busy"
        @click.stop="onPickAgent(agent)"
      >
        <span class="i-lucide-user-round shrink-0 text-base text-teal-600 dark:text-teal-300" />
        <span class="flex-1 truncate">{{ agent.name }}</span>
        <span
          v-if="conversation.meta?.assignee?.id === agent.id"
          class="i-lucide-check shrink-0 text-base text-green-700 dark:text-green-300"
        />
      </button>
    </template>
    <template v-else-if="panel === 'team'">
      <button
        type="button"
        class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-slate-50 disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
        :disabled="busy"
        @click.stop="onPickTeam(null)"
      >
        <span class="i-lucide-users-round shrink-0 text-base text-n-slate-11" />
        {{ t('BULK_ACTION.TEAMS.NONE') }}
      </button>
      <button
        v-for="team in teams"
        :key="team.id"
        type="button"
        class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-slate-50 disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
        :disabled="busy"
        @click.stop="onPickTeam(team)"
      >
        <span class="i-lucide-users-round shrink-0 text-base text-blue-500 dark:text-blue-300" />
        <span class="flex-1 truncate">{{ team.name }}</span>
        <span
          v-if="conversation.meta?.team?.id === team.id"
          class="i-lucide-check shrink-0 text-base text-green-700 dark:text-green-300"
        />
      </button>
    </template>
  </div>
</template>
