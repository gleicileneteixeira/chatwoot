<script setup>
import { computed, ref, watch } from 'vue';
import { getLastMessage } from 'dashboard/helper/conversationHelper';
import Avatar from 'next/avatar/Avatar.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import MessagePreview from './MessagePreview.vue';
import InboxName from '../InboxName.vue';
import TimeAgo from 'dashboard/components/ui/TimeAgo.vue';
import CardLabels from './conversationCardComponents/CardLabels.vue';
import CardPriorityIcon from 'dashboard/components-next/Conversation/ConversationCard/CardPriorityIcon.vue';
import UnreadBadge from 'dashboard/components-next/Conversation/ConversationCard/UnreadBadge.vue';
import SLACardLabel from './components/SLACardLabel.vue';
import VoiceCallStatus from './VoiceCallStatus.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ContactHovercard from 'dashboard/components-next/contact-hovercard/ContactHovercard.vue';
import ConversationCardRail from 'dashboard/routes/dashboard/kanban/components/ConversationCardRail.vue';

const props = defineProps({
  chat: { type: Object, required: true },
  currentContact: { type: Object, required: true },
  assignee: { type: Object, default: () => ({}) },
  inbox: { type: Object, default: () => ({}) },
  selected: { type: Boolean, default: false },
  isActiveChat: { type: Boolean, default: false },
  showAssignee: { type: Boolean, default: false },
  showInboxName: { type: Boolean, default: false },
  hideThumbnail: { type: Boolean, default: false },
  compact: { type: Boolean, default: false },
});

const emit = defineEmits([
  'click',
  'contextmenu',
  'selectConversation',
  'deSelectConversation',
]);

const hovered = ref(false);

const unreadCount = computed(() => props.chat.unread_count);
const hasUnread = computed(() => unreadCount.value > 0);
const lastMessageInChat = computed(() => getLastMessage(props.chat));
const conversationTitle = computed(
  () => props.chat.group_title || props.currentContact.name
);
const conversationAvatarName = computed(
  () => props.chat.group_title || props.currentContact.name
);
const conversationAvatarSrc = computed(() => {
  if (!props.chat.group) return props.currentContact.thumbnail;

  return (
    props.chat.group_picture ||
    props.chat.additional_attributes?.group_picture ||
    props.currentContact.thumbnail
  );
});

// TikTok: campo separado na lista — comentário não se confunde com DM.
const tiktokField = computed(() => {
  const attrs = props.chat.additional_attributes || {};
  const kind = attrs.tiktok_kind || attrs.kind;
  const username = (
    attrs.tiktok_username ||
    props.currentContact?.additional_attributes?.tiktok_username ||
    ''
  ).replace(/^@/, '');
  if (kind === 'comment')
    return { label: '💬 Comentário no post', mention: username ? `@${username}` : null, comment: true };
  if (kind === 'dm')
    return { label: '✉️ DM', mention: username ? `@${username}` : null, comment: false };
  return null;
});

const voiceCallData = computed(() => ({
  status: props.chat.additional_attributes?.call_status,
  direction: props.chat.additional_attributes?.call_direction,
}));

const showMetaSection = computed(() => {
  return (
    props.showInboxName ||
    (props.showAssignee && props.assignee.name) ||
    props.chat.priority
  );
});

const isAgentBotAssignee = computed(
  () => props.chat?.meta?.assignee_type === 'AgentBot'
);

const hasSlaPolicyId = computed(
  () => props.chat?.applied_sla?.id && !props.currentContact?.blocked
);

const showLabelsSection = computed(() => {
  return props.chat.labels?.length > 0 || hasSlaPolicyId.value;
});

const messagePreviewClass = computed(() => {
  return [
    hasUnread.value ? 'font-medium text-n-slate-12' : 'text-n-slate-11',
    !props.compact && hasUnread.value ? 'ltr:pr-4 rtl:pl-4' : '',
    props.compact && hasUnread.value ? 'ltr:pr-6 rtl:pl-6' : '',
  ];
});

const onThumbnailHover = () => {
  hovered.value = !props.hideThumbnail;
};

const onThumbnailLeave = () => {
  hovered.value = false;
};

const onSelectConversation = checked => {
  if (checked) {
    emit('selectConversation', props.chat.id, props.inbox.id);
  } else {
    emit('deSelectConversation', props.chat.id, props.inbox.id);
  }
};

const selectedModel = computed({
  get: () => props.selected,
  set: value => onSelectConversation(value),
});

watch(
  () => props.chat.id,
  () => {
    hovered.value = false;
  }
);
</script>

<template>
  <div
    class="relative flex items-start flex-grow-0 flex-shrink-0 w-auto max-w-full py-0 cursor-pointer conversation border-b border-n-slate-3 hover:border-n-surface-1 group hover:z-[1] focus-within:z-30 before:content-[none] before:absolute before:-top-px before:inset-x-0 before:h-px before:bg-n-surface-1 before:pointer-events-none hover:before:content-['']"
    :class="{
      'active animate-card-select bg-n-brand/10 dark:bg-n-brand/30 !border-n-surface-1':
        isActiveChat,
      'hover:bg-n-alpha-1 dark:hover:bg-n-alpha-3':
        !isActiveChat && !selected,
      'selected bg-n-slate-2 !border-n-surface-1': selected,
      // Respondida segurada em Não respondidas: apagadinha até clicar
      // na próxima; o hovercard teleporta para fora, não apaga junto.
      'opacity-70': chat.heldRepliedInWaiting,
      'px-0': compact,
      'px-3': !compact,
    }"
    @click="$emit('click', $event)"
    @contextmenu="$emit('contextmenu', $event)"
  >
    <div
      class="relative"
      @mouseenter="onThumbnailHover"
      @mouseleave="onThumbnailLeave"
    >
      <Avatar
        v-if="!hideThumbnail"
        :name="conversationAvatarName"
        :src="conversationAvatarSrc"
        :size="40"
        rounded-full
        :status="currentContact.availability_status"
        :class="!showInboxName ? 'mt-2' : 'mt-6'"
        hide-offline-status
      >
        <template #overlay="{ size }">
          <label
            v-if="hovered || selected"
            class="flex items-center justify-center rounded-full cursor-pointer absolute inset-0 z-10 backdrop-blur-[2px]"
            :style="{ width: `${size}px`, height: `${size}px` }"
            @click.stop
          >
            <Checkbox v-model="selectedModel" />
          </label>
        </template>
      </Avatar>
    </div>
    <div class="px-0 py-3.5 flex-1 min-w-0 border-line">
      <div
        v-if="showMetaSection"
        class="flex items-center min-w-0 gap-1"
        :class="{
          'ltr:ml-2 rtl:mr-2': !compact,
          'mx-2': compact,
        }"
      >
        <InboxName v-if="showInboxName" :inbox="inbox" class="flex-1 min-w-0" />
        <div
          class="flex items-baseline gap-2 flex-shrink-0"
          :class="{
            'flex-1 justify-between': !showInboxName,
          }"
        >
          <span
            v-if="showAssignee && assignee.name"
            class="text-n-slate-11 text-xs font-medium leading-3 py-0.5 px-0 inline-flex items-center gap-px truncate"
          >
            <Icon
              :icon="
                isAgentBotAssignee ? 'i-lucide-bot' : 'i-lucide-user-round'
              "
              class="size-3 text-n-slate-11 flex-shrink-0"
            />
            <span class="truncate">{{ assignee.name }}</span>
          </span>
          <CardPriorityIcon
            :priority="chat.priority"
            class="flex-shrink-0 !size-3.5"
          />
        </div>
      </div>
      <h4
        class="conversation--user text-sm my-0 mx-2 capitalize pt-0.5 text-ellipsis overflow-hidden whitespace-nowrap flex-1 min-w-0 ltr:pr-16 rtl:pl-16 text-n-slate-12"
        :class="hasUnread ? 'font-semibold' : 'font-medium'"
      >
        <ContactHovercard
          v-if="!chat.group"
          :contact-id="currentContact.id"
          :contact-name="currentContact.name"
          :conversation-display-id="chat.id"
        >
          <span class="truncate">{{ conversationTitle }}</span>
        </ContactHovercard>
        <template v-else>{{ conversationTitle }}</template>
      </h4>
      <p v-if="tiktokField" class="my-0 mx-2 leading-5 h-5 overflow-hidden whitespace-nowrap">
        <span
          class="px-1.5 py-0.5 rounded-full text-xs font-semibold"
          :class="tiktokField.comment ? 'bg-n-amber-3 text-n-amber-11' : 'bg-n-teal-3 text-n-teal-11'"
        >
          ♪ {{ tiktokField.label }}
        </span>
        <span v-if="tiktokField.mention" class="text-n-slate-11 text-xs ml-1">
          {{ tiktokField.mention }}
        </span>
      </p>
      <p
        v-if="chat.group && chat.group_contacts_count"
        class="text-n-slate-10 text-xs my-0 mx-2 leading-4 h-4 overflow-hidden text-ellipsis whitespace-nowrap"
      >
        {{ chat.group_contacts_count }} {{ $t('CONVERSATION.GROUP.MEMBERS') }}
      </p>
      <VoiceCallStatus
        v-if="voiceCallData.status"
        key="voice-status-row"
        :status="voiceCallData.status"
        :direction="voiceCallData.direction"
        :message-preview-class="messagePreviewClass"
      />
      <MessagePreview
        v-else-if="lastMessageInChat"
        key="message-preview"
        :message="lastMessageInChat"
        class="my-0 mx-2 leading-6 h-6 flex-1 min-w-0 text-sm"
        :class="messagePreviewClass"
      />
      <p
        v-else
        key="no-messages"
        class="text-n-slate-11 text-sm my-0 mx-2 leading-6 h-6 flex-1 min-w-0 overflow-hidden text-ellipsis whitespace-nowrap"
        :class="messagePreviewClass"
      >
        <fluent-icon
          size="16"
          class="-mt-0.5 align-middle inline-block text-n-slate-10"
          icon="info"
        />
        <span class="mx-0.5">
          {{ $t(`CHAT_LIST.NO_MESSAGES`) }}
        </span>
      </p>
      <div
        class="absolute flex flex-col ltr:right-3 rtl:left-3"
        :class="showMetaSection ? 'top-8' : 'top-4'"
      >
        <span class="ml-auto font-normal leading-4 text-xxs">
          <TimeAgo
            :last-activity-timestamp="chat.timestamp"
            :created-at-timestamp="chat.created_at"
            :conversation-id="chat.id"
          />
        </span>
        <span
          v-if="chat.heldRepliedInWaiting"
          class="ltr:ml-auto rtl:mr-auto mt-1 text-sm font-bold leading-4 text-n-teal-11"
          aria-hidden="true"
        >
          ✓
        </span>
        <UnreadBadge
          v-else-if="hasUnread"
          :count="unreadCount"
          class="ltr:ml-auto rtl:mr-auto mt-1"
        />
      </div>
      <CardLabels
        v-if="showLabelsSection"
        :conversation-labels="chat.labels"
        class="mt-0.5 mx-2 mb-0"
      >
        <template v-if="hasSlaPolicyId" #before>
          <!-- SLA pill only when the SLA is missed: a "due" countdown
               on every row is part of the clutter in the list. -->
          <SLACardLabel
            :chat="chat"
            missed-only
            class="ltr:mr-1 rtl:ml-1"
          />
        </template>
      </CardLabels>
    </div>
    <!-- Gavetinha horizontal no cantinho direito, igual à do Leads:
         só abre parando/clicando no cantinho, sem tirar o menu de
         botão direito. As notas do contato moram dentro dela
         (símbolo bonito, sem estender a linha do card); grupo não
         tem contato único, fica sem notas. -->
    <ConversationCardRail
      :conversation="chat"
      snooze-via-ninja
      :notes-contact-id="chat.group ? null : currentContact.id"
    />
  </div>
</template>
