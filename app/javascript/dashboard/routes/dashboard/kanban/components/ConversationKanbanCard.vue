<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { dynamicTime, shortTimestamp } from 'shared/helpers/timeHelper';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import ConversationApi from 'dashboard/api/inbox/conversation';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import ContactHovercard from 'dashboard/components-next/contact-hovercard/ContactHovercard.vue';
import CardActionRail from './CardActionRail.vue';
import ConversationQuickReplyBar from './ConversationQuickReplyBar.vue';

const props = defineProps({
  conversation: {
    type: Object,
    required: true,
  },
  inbox: {
    type: Object,
    default: null,
  },
  accountLabels: {
    type: Array,
    default: () => [],
  },
  selected: {
    type: Boolean,
    default: false,
  },
  selectionMode: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits([
  'open',
  'toggle-select',
  'conversation-updated',
  'snooze',
  'deleted',
]);

const { t } = useI18n();
const store = useStore();

const sender = computed(() => props.conversation.meta?.sender || {});
const contactName = computed(() => sender.value.name || '');
// Prévia é a última mensagem de verdade (recebida ou enviada),
// nunca registro de atividade ("visualizada por", "marcada como
// pendente/resolvida"). O payload traz last_non_activity_message;
// messages[0] só serve se não for atividade (message_type 2).
const lastMessage = computed(() => {
  const conversation = props.conversation;
  const message =
    conversation.last_non_activity_message ||
    (conversation.messages?.[0]?.message_type !== 2
      ? conversation.messages[0]
      : null);
  if (!message) return '';
  if (message.content) return message.content;
  // Última mensagem é mídia: prévia mostra o tipo em português
  // ("Mensagem de áudio"), igual à lista de Conversas.
  if (message.content_type === 'sticker') {
    return t('CHAT_LIST.ATTACHMENTS.sticker.CONTENT');
  }
  const fileType = message.attachments?.[0]?.file_type;
  if (!fileType) return '';
  const key = `CHAT_LIST.ATTACHMENTS.${fileType}.CONTENT`;
  const label = t(key);
  return label === key ? t('CHAT_LIST.ATTACHMENTS.file.CONTENT') : label;
});
// Mensagem grande cresce para baixo no card (a coluna não alarga):
// mostra até 6 linhas e, se passar disso, corta com "Ler mais", que
// abre a janela suspensa da conversa. A estimativa é pelo tamanho do
// texto e pelas quebras de linha dele.
const isLongMessage = computed(() => {
  const text = lastMessage.value;
  return text.length > 220 || text.split('\n').length > 6;
});
const assigneeName = computed(
  () =>
    props.conversation.meta?.assignee?.name ||
    t('KANBAN.CONVERSATION_KANBAN_NO_ASSIGNEE')
);
const lastActivityAt = computed(() => {
  const timestamp =
    props.conversation.timestamp || props.conversation.last_activity_at;
  return timestamp ? shortTimestamp(dynamicTime(timestamp)) : '';
});
// ChannelIcon precisa de um objeto caixa; quando a caixa não veio
// carregada, usa o canal da conversa (Channel::...). O ícone sai na cor
// da marca (WhatsApp verde, TikTok, etc.), igual ao Kommo.
const channelInbox = computed(
  () =>
    props.inbox ?? {
      channel_type: props.conversation.meta?.channel || '',
    }
);
// "de: WhatsApp" / "de: TikTok": o nome da caixa é o que a usuária
// reconhece, igual ao "from: Instagram" do Kommo.
const inboxLabel = computed(() => props.inbox?.name || '');
// Etiquetas da conversa (as do Chatwoot, já vêm no payload): chips
// compactos, no máximo 3 no card e o resto em "+N" com a lista no
// hover, para não poluir. Não existe etiqueta de contato nem de
// negócio hoje — só a da conversa.
const MAX_VISIBLE_LABELS = 3;
const visibleLabels = computed(() =>
  (props.conversation.labels || []).slice(0, MAX_VISIBLE_LABELS)
);
const hiddenLabels = computed(() =>
  (props.conversation.labels || []).slice(MAX_VISIBLE_LABELS)
);
const labelColor = title => {
  const found = (props.accountLabels || []).find(
    label => label.title === title
  );
  return found?.color || '#94a3b8';
};

// Gavetinha lateral (hover), igual à referência: mesmas ações do
// menu de botão direito das Conversas, sem tirar esse menu de lá.
const teams = useMapGetter('teams/getTeams');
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
const railPanel = ref(null); // priority | label | agent | team
const railBusy = ref(false);

const railActions = computed(() => {
  const status = props.conversation.status;
  const actions = [
    (props.conversation.unread_count || 0) > 0
      ? {
          key: 'mark-read',
          icon: 'i-lucide-mail-open',
          label: t('CONVERSATION.CARD_CONTEXT_MENU.MARK_AS_READ'),
          colorClass: 'text-sky-500',
        }
      : {
          key: 'mark-unread',
          icon: 'i-lucide-mail',
          label: t('CONVERSATION.CARD_CONTEXT_MENU.MARK_AS_UNREAD'),
          colorClass: 'text-sky-500',
        },
  ];
  if (status !== 'resolved') {
    actions.push({
      key: 'resolve',
      icon: 'i-lucide-circle-check',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.RESOLVED'),
      colorClass: 'text-green-500',
    });
  } else {
    actions.push({
      key: 'reopen',
      icon: 'i-lucide-rotate-ccw',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.REOPEN'),
      colorClass: 'text-green-500',
    });
  }
  if (status !== 'pending') {
    actions.push({
      key: 'pending',
      icon: 'i-lucide-clock',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.PENDING'),
      colorClass: 'text-amber-500',
    });
  }
  if (status === 'open') {
    actions.push({
      key: 'snooze',
      icon: 'i-lucide-alarm-clock',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.SNOOZE.TITLE'),
      colorClass: 'text-indigo-500',
    });
  }
  actions.push(
    {
      key: 'priority',
      icon: 'i-lucide-flag',
      label: t('CONVERSATION.PRIORITY.TITLE'),
      colorClass: 'text-rose-500',
    },
    {
      key: 'label',
      icon: 'i-lucide-tag',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.ASSIGN_LABEL'),
      colorClass: 'text-violet-500',
    },
    {
      key: 'agent',
      icon: 'i-lucide-user-round-plus',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.ASSIGN_AGENT'),
      colorClass: 'text-teal-500',
    },
    {
      key: 'team',
      icon: 'i-lucide-users-round',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.ASSIGN_TEAM'),
      colorClass: 'text-blue-500',
    }
  );
  if (isAdmin.value) {
    actions.push({
      key: 'delete',
      icon: 'i-lucide-trash-2',
      label: t('CONVERSATION.CARD_CONTEXT_MENU.DELETE'),
      colorClass: 'text-red-500',
    });
  }
  return actions;
});

const priorityOptions = computed(() =>
  ['urgent', 'high', 'medium', 'low', null].map(value => ({
    value,
    label: t(
      `CONVERSATION.PRIORITY.OPTIONS.${(value || 'none').toUpperCase()}`
    ),
  }))
);

const runRailAction = async (action, changes) => {
  if (railBusy.value) return;
  railBusy.value = true;
  try {
    await action();
    railPanel.value = null;
    if (changes) {
      emit('conversation-updated', {
        id: props.conversation.id,
        ...changes,
      });
    }
  } catch {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    railBusy.value = false;
  }
};

const setStatus = status =>
  runRailAction(
    () =>
      ConversationApi.toggleStatus({
        conversationId: props.conversation.id,
        status,
      }),
    {
      status,
      lead_column_id: null,
      ...(status === 'resolved' ? { waiting_since: 0 } : {}),
    }
  );

const onRailAction = key => {
  if (['priority', 'label', 'agent', 'team'].includes(key)) {
    railPanel.value = railPanel.value === key ? null : key;
    if (key === 'agent') {
      store
        .dispatch('inboxAssignableAgents/fetch', [props.conversation.inbox_id])
        .catch(() => {});
    }
    if (key === 'team' && !teams.value?.length) {
      store.dispatch('teams/get').catch(() => {});
    }
    return;
  }
  railPanel.value = null;
  if (key === 'mark-read') {
    runRailAction(
      () => store.dispatch('markMessagesRead', { id: props.conversation.id }),
      { unread_count: 0 }
    );
  } else if (key === 'mark-unread') {
    runRailAction(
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
    emit('snooze', props.conversation);
  } else if (key === 'delete') {
    // eslint-disable-next-line no-alert
    if (!window.confirm(t('CONVERSATION.DELETE_CONVERSATION.DESCRIPTION')))
      return;
    runRailAction(async () => {
      await store.dispatch('deleteConversation', props.conversation.id);
      emit('deleted', props.conversation);
      useAlert(t('CONVERSATION.SUCCESS_DELETE_CONVERSATION'));
    });
  }
};

const onPickPriority = value =>
  runRailAction(
    () =>
      store.dispatch('assignPriority', {
        conversationId: props.conversation.id,
        priority: value,
      }),
    { priority: value }
  );

const onToggleLabel = label => {
  const assigned = (props.conversation.labels || []).includes(label.title);
  runRailAction(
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
  runRailAction(
    () =>
      ConversationApi.assignAgent({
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
  runRailAction(
    () =>
      ConversationApi.assignTeam({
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

// Simples, como ela pediu: clicar no card (mensagem, "Ler mais" ou
// corpo) abre a janela flutuante. Arrastar é só pelo nome/cabeçalho
// (handle do quadro), então clique e arraste não se atrapalham e não
// precisa de guarda nenhuma aqui.
</script>

<template>
  <div
    role="button"
    tabindex="0"
    class="group relative cursor-pointer rounded-lg border border-slate-200 bg-white p-2 shadow-sm transition hover:shadow-md dark:border-slate-700 dark:bg-slate-800"
    :class="selected ? 'ring-2 ring-violet-400 dark:ring-violet-500' : ''"
    @click="emit('open', conversation)"
    @keydown.enter="emit('open', conversation)"
  >
    <!-- Cabeçalho com o nome é a área de arrastar (handle do quadro):
      segurar aqui e arrastar move o card; clicar na mensagem ou no
      "Ler mais" abre a janela flutuante, sem arrastar. -->
    <div
      class="card-drag-handle flex cursor-grab items-start gap-2 active:cursor-grabbing"
      :title="t('KANBAN.DRAG_BY_NAME')"
    >
      <input
        v-if="selectionMode"
        type="checkbox"
        :checked="selected"
        class="leads-no-drag mt-2 h-4 w-4 shrink-0 cursor-pointer accent-violet-500"
        :aria-label="contactName"
        @pointerdown.stop
        @mousedown.stop
        @click.stop="emit('toggle-select', conversation)"
      />
      <!-- Sem foto não mostra nada: sem círculo e sem iniciais, como no
        card do negócio. -->
      <Avatar
        v-if="sender.thumbnail"
        :name="contactName"
        :src="sender.thumbnail"
        :size="32"
        rounded-full
      />
      <div class="min-w-0 flex-1">
        <div class="flex items-center justify-between gap-2">
          <h4
            class="min-w-0 truncate text-sm font-semibold leading-tight text-slate-900 dark:text-white"
          >
            <ContactHovercard
              :contact-id="sender.id"
              :contact-name="contactName"
              :conversation-display-id="conversation.id"
            >
              <span class="truncate">{{ contactName }}</span>
            </ContactHovercard>
          </h4>
          <div class="flex shrink-0 items-center gap-1.5">
            <!-- Abrir e responder sem depender do clique no card inteiro:
              o arrastar não rouba este botão. -->
            <button
              type="button"
              class="leads-no-drag flex size-9 items-center justify-center rounded-lg text-violet-500 transition hover:bg-violet-100 dark:text-violet-300 dark:hover:bg-violet-500/20"
              :aria-label="t('KANBAN.OPEN_CONVERSATION')"
              :title="t('KANBAN.OPEN_CONVERSATION')"
              @pointerdown.stop
              @mousedown.stop
              @touchstart.stop
              @click.stop="emit('open', conversation)"
            >
              <span class="i-lucide-message-circle text-lg" />
            </button>
            <span
              v-if="(conversation.unread_count || 0) > 0"
              class="flex h-5 min-w-5 items-center justify-center rounded-full bg-green-500 px-1.5 text-xs font-semibold text-white"
            >
              {{ conversation.unread_count }}
            </span>
            <span class="text-xs text-slate-400 dark:text-slate-500">
              {{ lastActivityAt }}
            </span>
          </div>
        </div>
        <div
          v-if="inboxLabel"
          class="flex items-center gap-1 text-xs leading-tight text-slate-500 dark:text-slate-400"
        >
          <ChannelIcon
            :inbox="channelInbox"
            use-brand-icon
            class="size-3.5 shrink-0 text-slate-500 dark:text-slate-400"
          />
          <span class="truncate">
            {{ t('KANBAN.CONVERSATION_KANBAN_FROM', { channel: inboxLabel }) }}
          </span>
        </div>
      </div>
    </div>
    <!-- Mensagem grande cresce para baixo, nunca para o lado: até 6
      linhas no card e, se for maior ainda, "Ler mais" abre a janela
      suspensa. Sem dica de mouse com a mensagem inteira: ela virava
      uma faixa horizontal gigante cobrindo a tela. -->
    <div
      v-if="lastMessage"
      class="mt-1.5 rounded-lg bg-slate-100 px-2 py-1 dark:bg-slate-700/60"
    >
      <p
        class="line-clamp-6 whitespace-pre-line break-words text-sm text-slate-600 dark:text-slate-300"
      >
        {{ lastMessage }}
      </p>
      <button
        v-if="isLongMessage"
        type="button"
        class="leads-no-drag mt-1 flex min-h-9 items-center gap-1 text-sm font-semibold text-violet-600 hover:underline dark:text-violet-300"
        @pointerdown.stop
        @mousedown.stop
        @touchstart.stop
        @click.stop="emit('open', conversation)"
      >
        {{ t('KANBAN.READ_MORE_MESSAGE') }}
        <span class="i-lucide-chevron-down text-base" />
      </button>
    </div>
    <div
      v-if="(conversation.labels || []).length > 0"
      class="mt-1.5 flex flex-wrap items-center gap-1.5"
    >
      <!-- Cor da etiqueta vem do dado (cada etiqueta tem sua cor): não dá para ser classe Tailwind. -->
      <span
        v-for="label in visibleLabels"
        :key="label"
        class="max-w-28 truncate rounded-full px-2 py-0.5 text-xs font-medium text-white"
        :style="{ backgroundColor: labelColor(label) }"
      >
        {{ label }}
      </span>
      <span
        v-if="hiddenLabels.length > 0"
        v-tooltip.top="{
          content: hiddenLabels.join(', '),
          delay: { show: 500, hide: 0 },
        }"
        class="rounded-full bg-slate-200 px-2 py-0.5 text-xs font-medium text-slate-600 dark:bg-slate-700 dark:text-slate-300"
      >
        +{{ hiddenLabels.length }}
      </span>
      <span
        class="ml-auto text-xs text-slate-400 dark:text-slate-500"
      >
        {{ assigneeName }}
      </span>
    </div>
    <p
      v-else
      class="mt-1 text-right text-xs leading-tight text-slate-400 dark:text-slate-500"
    >
      {{ assigneeName }}
    </p>

    <CardActionRail
      v-if="!selectionMode"
      :actions="railActions"
      @action="onRailAction"
    />
    <div
      v-if="railPanel"
      class="leads-no-drag mt-1.5 flex max-h-48 flex-col gap-0.5 overflow-y-auto rounded-lg border border-slate-200 bg-slate-50 p-1.5 dark:border-slate-700 dark:bg-slate-900"
      @click.stop
      @mousedown.stop
      @pointerdown.stop
      @touchstart.stop
    >
      <template v-if="railPanel === 'priority'">
        <button
          v-for="option in priorityOptions"
          :key="option.value || 'none'"
          type="button"
          class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-white disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
          :disabled="railBusy"
          @click.stop="onPickPriority(option.value)"
        >
          <span class="i-lucide-flag shrink-0 text-base text-rose-500" />
          <span class="flex-1">{{ option.label }}</span>
          <span
            v-if="(conversation.priority || null) === option.value"
            class="i-lucide-check shrink-0 text-base text-green-500"
          />
        </button>
      </template>
      <template v-else-if="railPanel === 'label'">
        <button
          v-for="label in accountLabels"
          :key="label.id"
          type="button"
          class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-white disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
          :disabled="railBusy"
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
            class="i-lucide-check shrink-0 text-base text-green-500"
          />
        </button>
      </template>
      <template v-else-if="railPanel === 'agent'">
        <button
          type="button"
          class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-white disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
          :disabled="railBusy"
          @click.stop="onPickAgent(null)"
        >
          <span class="i-lucide-user-round-x shrink-0 text-base text-slate-400" />
          {{ t('KANBAN.CONVERSATION_KANBAN_NO_ASSIGNEE') }}
        </button>
        <button
          v-for="agent in assignableAgents"
          :key="agent.id"
          type="button"
          class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-white disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
          :disabled="railBusy"
          @click.stop="onPickAgent(agent)"
        >
          <span class="i-lucide-user-round shrink-0 text-base text-teal-500" />
          <span class="flex-1 truncate">{{ agent.name }}</span>
          <span
            v-if="conversation.meta?.assignee?.id === agent.id"
            class="i-lucide-check shrink-0 text-base text-green-500"
          />
        </button>
      </template>
      <template v-else-if="railPanel === 'team'">
        <button
          type="button"
          class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-white disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
          :disabled="railBusy"
          @click.stop="onPickTeam(null)"
        >
          <span class="i-lucide-users-round shrink-0 text-base text-slate-400" />
          {{ t('BULK_ACTION.TEAMS.NONE') }}
        </button>
        <button
          v-for="team in teams"
          :key="team.id"
          type="button"
          class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-white disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
          :disabled="railBusy"
          @click.stop="onPickTeam(team)"
        >
          <span class="i-lucide-users-round shrink-0 text-base text-blue-500" />
          <span class="flex-1 truncate">{{ team.name }}</span>
          <span
            v-if="conversation.meta?.team?.id === team.id"
            class="i-lucide-check shrink-0 text-base text-green-500"
          />
        </button>
      </template>
    </div>
    <!-- Resposta pequena direto do card, sem abrir a janela. No modo
      de seleção ela some para não roubar o toque de selecionar. -->
    <ConversationQuickReplyBar
      v-if="!selectionMode"
      :conversation="conversation"
      :inbox="inbox"
      @conversation-updated="emit('conversation-updated', $event)"
    />
  </div>
</template>
