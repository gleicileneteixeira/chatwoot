<script setup>
import { computed, ref, onBeforeMount } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { MESSAGE_TYPE } from 'shared/constants/messages';
import { dynamicTime, shortTimestamp } from 'shared/helpers/timeHelper';
import {
  snoozedReopenTimeToTimestamp,
  shortenSnoozeTime,
} from 'dashboard/helper/snoozeHelpers';
import { NOTIFICATION_TYPES_MAPPING } from 'dashboard/routes/dashboard/inbox/helpers/InboxViewHelpers';

import Icon from 'dashboard/components-next/icon/Icon.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import CardPriorityIcon from 'dashboard/components-next/Conversation/ConversationCard/CardPriorityIcon.vue';
import SLACardLabel from 'dashboard/components-next/Conversation/ConversationCard/SLACardLabel.vue';
import InboxContextMenu from 'dashboard/routes/dashboard/inbox/components/InboxContextMenu.vue';

const props = defineProps({
  inboxItem: { type: Object, default: () => ({}) },
  stateInbox: { type: Object, default: () => ({}) },
});

const emit = defineEmits([
  'click',
  'contextMenuOpen',
  'contextMenuClose',
  'markNotificationAsRead',
  'markNotificationAsUnRead',
  'deleteNotification',
]);

const { t } = useI18n();

const isContextMenuOpen = ref(false);
const contextMenuPosition = ref({ x: null, y: null });
const slaCardLabel = ref(null);

const getMessageClasses = {
  emphasis: 'text-sm font-medium text-n-slate-11',
  emphasisUnread: 'text-sm font-medium text-n-slate-12',
  normal: 'text-sm font-normal text-n-slate-11',
  normalUnread: 'text-sm text-n-slate-12',
};

const primaryActor = computed(() => props.inboxItem?.primaryActor);
const meta = computed(() => primaryActor.value?.meta);
const assigneeMeta = computed(() => meta.value?.sender);
// Grupo se identifica pelo nome/foto do grupo; quem mandou fica na prévia.
const isGroup = computed(() => !!primaryActor.value?.group);
const groupTitle = computed(() => primaryActor.value?.groupTitle || '');
const avatarName = computed(() =>
  isGroup.value && groupTitle.value ? groupTitle.value : assigneeMeta.value?.name
);
const avatarSrc = computed(() =>
  isGroup.value
    ? primaryActor.value?.groupPicture || assigneeMeta.value?.thumbnail
    : assigneeMeta.value?.thumbnail
);
const isUnread = computed(() => !props.inboxItem?.readAt);
// Aviso do sistema: ícone próprio (calendário no agendamento, canal com
// alerta na caixa), título + nome/observação no corpo.
const isSystem = computed(() => Boolean(props.inboxItem?.meta?.system));
const isTask = computed(() =>
  ['task_due_soon', 'task_overdue'].includes(props.inboxItem?.notificationType)
);
const isStale = computed(() =>
  ['lead_stale', 'deal_stale'].includes(props.inboxItem?.notificationType)
);
const channelInbox = computed(() => ({
  channel_type: props.inboxItem?.meta?.channel_type,
  tiktok_lite: props.inboxItem?.meta?.tiktok_lite,
}));
const inbox = computed(() => props.stateInbox);

const hasSlaThreshold = computed(() => {
  return slaCardLabel.value?.hasSlaThreshold && primaryActor.value?.slaPolicyId;
});

const lastActivityAt = computed(() => {
  const timestamp = props.inboxItem?.lastActivityAt;
  return timestamp ? shortTimestamp(dynamicTime(timestamp)) : '';
});

const menuItems = computed(() => [
  {
    key: isUnread.value ? 'mark_as_read' : 'mark_as_unread',
    icon: isUnread.value ? 'mail' : 'mail-unread',
    label: t(`INBOX.MENU_ITEM.MARK_AS_${isUnread.value ? 'READ' : 'UNREAD'}`),
  },
  { key: 'delete', icon: 'delete', label: t('INBOX.MENU_ITEM.DELETE') },
]);

const messageClasses = computed(() => ({
  emphasis: isUnread.value
    ? getMessageClasses.emphasisUnread
    : getMessageClasses.emphasis,
  normal: isUnread.value
    ? getMessageClasses.normalUnread
    : getMessageClasses.normal,
}));

const formatPushMessage = message => {
  if (message.startsWith(': ')) {
    return message.slice(2);
  }

  return message.replace(/^([^:]+):/g, (match, name) => {
    return `<span class="${messageClasses.value.emphasis}">${name}:</span>`;
  });
};

const conversationById = useMapGetter('getConversationById');

// A prévia acompanha a última mensagem real da conversa: se a conversa
// está carregada, usa a mensagem mais nova dela ao vivo; senão, a prévia
// que o servidor calculou. Menção mantém o texto da menção.
const previewMessage = computed(() => {
  if (isSystem.value) {
    return [props.inboxItem?.pushMessageTitle, props.inboxItem?.pushMessageBody]
      .filter(Boolean)
      .join(' — ');
  }
  const serverPreview =
    props.inboxItem?.previewMessageBody || props.inboxItem?.pushMessageBody;
  if (props.inboxItem?.notificationType === 'conversation_mention') {
    return serverPreview;
  }
  const chat = conversationById.value(props.inboxItem?.primaryActor?.id);
  const lastMessage = [...(chat?.messages || [])]
    .reverse()
    .find(
      message =>
        message.message_type !== MESSAGE_TYPE.ACTIVITY && !message.private
    );
  if (!lastMessage?.content) return serverPreview;
  const senderName = lastMessage.sender?.name;
  return senderName
    ? `${senderName}: ${lastMessage.content}`
    : lastMessage.content;
});

const formattedMessage = computed(() => {
  const messageContent = `<span class="${messageClasses.value.normal}">${formatPushMessage(previewMessage.value || '')}</span>`;

  return isUnread.value
    ? `<span class="inline-flex flex-shrink-0 w-2 h-2 mb-px rounded-full bg-n-iris-10 ltr:mr-1 rtl:ml-1"></span> ${messageContent}`
    : messageContent;
});

const notificationDetails = computed(() => {
  const type = props.inboxItem?.notificationType?.toUpperCase() || '';
  const [icon = '', color = 'text-n-blue-11'] =
    NOTIFICATION_TYPES_MAPPING[type] || [];
  return { text: type ? t(`INBOX.TYPES_NEXT.${type}`) : '', icon, color };
});

const snoozedUntilTime = computed(() => {
  const { snoozedUntil } = props.inboxItem;
  if (!snoozedUntil) return null;
  return shortenSnoozeTime(
    dynamicTime(snoozedReopenTimeToTimestamp(snoozedUntil))
  );
});

const hasLastSnoozed = computed(() => props.inboxItem?.meta?.lastSnoozedAt);

const snoozedText = computed(() => {
  return !hasLastSnoozed.value
    ? t('INBOX.TYPES_NEXT.SNOOZED_UNTIL', {
        time: shortTimestamp(snoozedUntilTime.value),
      })
    : t('INBOX.TYPES_NEXT.SNOOZED_ENDS');
});

const contextMenuActions = {
  close: () => {
    isContextMenuOpen.value = false;
    contextMenuPosition.value = { x: null, y: null };
    emit('contextMenuClose');
  },
  open: e => {
    e.preventDefault();
    contextMenuPosition.value = {
      x: e.pageX || e.clientX,
      y: e.pageY || e.clientY,
    };
    isContextMenuOpen.value = true;
    emit('contextMenuOpen');
  },
  handle: key => {
    const actions = {
      mark_as_read: () => emit('markNotificationAsRead', props.inboxItem),
      mark_as_unread: () => emit('markNotificationAsUnRead', props.inboxItem),
      delete: () => emit('deleteNotification', props.inboxItem),
    };
    actions[key]?.();
  },
};

onBeforeMount(contextMenuActions.close);
</script>

<template>
  <div
    role="button"
    class="flex flex-col w-full gap-1 p-3 transition-all duration-300 ease-in-out cursor-pointer"
    @contextmenu="contextMenuActions.open($event)"
    @click="emit('click')"
  >
    <div class="flex items-start gap-2">
      <span
        v-if="isSystem"
        class="relative flex items-center justify-center flex-shrink-0 mt-0.5 rounded-full size-7"
        :class="isTask ? 'bg-n-solid-violet text-n-violet-11' : 'bg-n-solid-amber text-n-amber-11'"
      >
        <span v-if="isTask" class="i-lucide-calendar-clock size-4" />
        <span v-else-if="isStale" class="i-lucide-hourglass size-4" />
        <template v-else>
          <ChannelIcon :inbox="channelInbox" use-brand-icon class="size-4" />
          <span class="absolute -top-0.5 -right-0.5 i-lucide-triangle-alert size-3 text-n-ruby-11" />
        </template>
      </span>
      <Avatar
        v-else
        :name="avatarName"
        :src="avatarSrc"
        :size="20"
        rounded-full
        class="mt-1 flex-shrink-0"
      />
      <div class="min-w-0">
        <p
          v-if="isGroup && groupTitle"
          class="mb-0 truncate text-sm font-medium text-n-slate-12"
        >
          {{ groupTitle }}
        </p>
        <p v-dompurify-html="formattedMessage" class="mb-0 line-clamp-2" />
      </div>
    </div>
    <div class="flex items-center justify-between h-6 gap-2">
      <div class="flex items-center flex-1 min-w-0 gap-1">
        <div
          v-if="snoozedUntilTime || hasLastSnoozed"
          class="flex items-center w-full min-w-0 gap-2 ltr:pl-1 rtl:pr-1"
        >
          <Icon
            :icon="
              !hasLastSnoozed
                ? 'i-lucide-alarm-clock-plus'
                : 'i-lucide-alarm-clock-off'
            "
            class="flex-shrink-0 size-4"
            :class="!isUnread ? 'text-n-slate-11' : 'text-n-blue-11'"
          />
          <span
            class="text-xs font-medium truncate"
            :class="!isUnread ? 'text-n-slate-11' : 'text-n-blue-11'"
          >
            {{ snoozedText }}
          </span>
        </div>
        <div
          v-else-if="notificationDetails.text"
          class="flex items-center w-full min-w-0 gap-2 ltr:pl-1 rtl:pr-1"
        >
          <Icon
            :icon="notificationDetails.icon"
            :class="isUnread ? notificationDetails.color : 'text-n-slate-11'"
            class="flex-shrink-0 size-4"
          />
          <span
            class="text-xs font-medium truncate"
            :class="isUnread ? notificationDetails.color : 'text-n-slate-11'"
          >
            {{ notificationDetails.text }}
          </span>
        </div>
      </div>
      <div class="flex items-center flex-shrink-0 gap-2">
        <SLACardLabel
          v-show="hasSlaThreshold"
          ref="slaCardLabel"
          :conversation="primaryActor"
          class="[&>span]:text-xs"
          :class="
            !isUnread && '[&>span]:text-n-slate-11 [&>div>svg]:fill-n-slate-11'
          "
        />
        <div v-if="hasSlaThreshold" class="w-px h-3 rounded-sm bg-n-slate-4" />
        <CardPriorityIcon
          v-if="primaryActor?.priority"
          :priority="primaryActor?.priority"
          class="[&>svg]:size-4"
        />
        <!-- Ícone do canal na cor da marca (WhatsApp verde, TikTok, etc.),
          igual ao Kommo; canais sem variante de marca usam o glifo
          monocromático, que herda o cinza do círculo. -->
        <div
          v-if="inbox"
          v-tooltip.left="inbox?.name"
          class="flex items-center justify-center flex-shrink-0 rounded-full bg-n-alpha-2 size-4"
        >
          <ChannelIcon
            :inbox="inbox"
            use-brand-icon
            class="flex-shrink-0 text-n-slate-11 size-2.5"
          />
        </div>
        <span class="text-xs text-n-slate-10">
          {{ lastActivityAt }}
        </span>
      </div>
    </div>
    <InboxContextMenu
      v-if="isContextMenuOpen"
      :context-menu-position="contextMenuPosition"
      :menu-items="menuItems"
      @close="contextMenuActions.close"
      @select-action="contextMenuActions.handle"
    />
  </div>
</template>
