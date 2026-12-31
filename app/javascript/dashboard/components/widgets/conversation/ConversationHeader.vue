<script setup>
import { computed, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useStore } from 'vuex';
import { useElementSize } from '@vueuse/core';
import BackButton from '../BackButton.vue';
import InboxName from '../InboxName.vue';
import MoreActions from './MoreActions.vue';
import Avatar from 'next/avatar/Avatar.vue';
import SLACardLabel from './components/SLACardLabel.vue';
import ConversationCallButton from './ConversationCallButton.vue';
import wootConstants from 'dashboard/constants/globals';
import { conversationListPageURL } from 'dashboard/helper/URLHelper';
import { snoozedReopenTime } from 'dashboard/helper/snoozeHelpers';
import { useInbox } from 'dashboard/composables/useInbox';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { useAlert } from 'dashboard/composables';

const props = defineProps({
  chat: {
    type: Object,
    default: () => ({}),
  },
  showBackButton: {
    type: Boolean,
    default: false,
  },
  backListCount: {
    type: Number,
    default: 0,
  },
  backListLabel: {
    type: String,
    default: '',
  },
});

const { t } = useI18n();
const store = useStore();
const route = useRoute();
const conversationHeader = ref(null);
const { width } = useElementSize(conversationHeader);
const { isAWebWidgetInbox } = useInbox();

const currentChat = computed(() => store.getters.getSelectedChat);
const accountId = computed(() => store.getters.getCurrentAccountId);

const chatMetadata = computed(() => props.chat.meta);

const backButtonUrl = computed(() => {
  const {
    params: { inbox_id: inboxId, label, teamId, id: customViewId },
    name,
  } = route;

  const conversationTypeMap = {
    conversation_through_mentions: 'mention',
    conversation_through_participating: 'participating',
    conversation_through_unattended: 'unattended',
  };
  return conversationListPageURL({
    accountId: accountId.value,
    inboxId,
    label,
    teamId,
    conversationType: conversationTypeMap[name],
    customViewId,
  });
});

const isHMACVerified = computed(() => {
  if (!isAWebWidgetInbox.value) {
    return true;
  }
  return chatMetadata.value.hmac_verified;
});

const currentContact = computed(() =>
  store.getters['contacts/getContact'](props.chat.meta.sender.id)
);
const conversationTitle = computed(
  () => props.chat.group_title || currentContact.value?.name
);

const conversationAvatarSrc = computed(() => {
  if (!props.chat.group) return currentContact.value?.thumbnail;

  return (
    props.chat.group_picture ||
    props.chat.additional_attributes?.group_picture ||
    currentContact.value?.thumbnail
  );
});

const isSnoozed = computed(
  () => currentChat.value.status === wootConstants.STATUS_TYPE.SNOOZED
);

const snoozedDisplayText = computed(() => {
  const { snoozed_until: snoozedUntil } = currentChat.value;
  if (snoozedUntil) {
    return `${t('CONVERSATION.HEADER.SNOOZED_UNTIL')} ${snoozedReopenTime(snoozedUntil)}`;
  }
  return t('CONVERSATION.HEADER.SNOOZED_UNTIL_NEXT_REPLY');
});

// Origem TikTok amarrada na conversa: @ da pessoa, DM/comentário e vídeo,
// para ela saber em cima de qual comentário a resposta vai sair.
const tiktokOrigin = computed(() => {
  const attrs = props.chat.additional_attributes || {};
  const contactAttrs = currentContact.value?.additional_attributes || {};
  const kind = attrs.tiktok_kind || attrs.kind;
  const username = (
    attrs.tiktok_username ||
    contactAttrs.tiktok_username ||
    contactAttrs.social_profiles?.tiktok ||
    contactAttrs.username ||
    ''
  ).replace(/^@/, '');
  if (!kind && !username) return null;
  const label =
    kind === 'comment'
      ? 'TikTok Comentário'
      : kind === 'dm'
        ? 'TikTok DM'
        : null;
  const conversationUrl =
    attrs.tiktok_conversation_url || attrs.conversation_url || null;
  const isComment = kind === 'comment';
  const commentUrl = attrs.tiktok_comment_url || attrs.comment_url || null;
  const studioUrl = attrs.tiktok_studio_url || attrs.studio_url || null;
  return {
    mention: username ? `@${username}` : null,
    isComment,
    commentLiked:
      attrs.tiktok_comment_like_state === 'liked' ||
      Boolean(attrs.tiktok_comment_liked_at),
    dmInviteSent:
      attrs.tiktok_dm_invite_state === 'sent' ||
      Boolean(attrs.tiktok_dm_invite_sent_at),
    comboDone: attrs.tiktok_comment_combo_state === 'done',
    comboSteps: attrs.tiktok_comment_combo_steps || null,
    comboReplyText: attrs.tiktok_comment_combo_reply_text || null,
    comboDmText: attrs.tiktok_comment_combo_dm_text || null,
    // Campo separado e claro: comentário não é DM.
    fieldLabel: isComment
      ? '💬 Comentário no post'
      : kind === 'dm'
        ? '✉️ DM'
        : null,
    // Clique no símbolo/palavra tiktok abaixo do nome: comentário abre
    // o link guardado do comentário, senão o Studio guardado, senão o
    // Studio padrão de comentários. DM abre a conversa guardada, senão
    // o perfil. Sem @ e sem link, nenhum link quebrado.
    openUrl: isComment
      ? commentUrl ||
        studioUrl ||
        'https://www.tiktok.com/tiktokstudio/comment'
      : conversationUrl ||
        (username ? `https://www.tiktok.com/@${username}` : null),
    openLabel: isComment
      ? 'Abrir comentário no TikTok Studio'
      : conversationUrl
        ? 'Abrir conversa no TikTok'
        : 'Abrir perfil no TikTok',
    label,
    videoTitle:
      attrs.tiktok_video_title ||
      attrs.video_title ||
      attrs.tiktok_post_title ||
      attrs.post_title ||
      null,
    videoUrl:
      attrs.tiktok_video_url ||
      attrs.video_url ||
      attrs.tiktok_post_url ||
      attrs.post_url ||
      null,
  };
});


// Curtir o comentário original: só conversa TikTok comentário (DM não tem
// botão). Idempotente no servidor; já curtido não chama de novo.
const likeState = ref(null); // null | 'liking' | 'liked' | 'error'
const likeError = ref('');
const likeComment = async () => {
  if (likeState.value === 'liking' || likeState.value === 'liked') return;
  likeState.value = 'liking';
  likeError.value = '';
  try {
    await window.axios.post(
      `/api/v1/accounts/${accountId.value}/conversations/${props.chat.id}/tiktok_comment_like`
    );
    likeState.value = 'liked';
  } catch (error) {
    likeState.value = 'error';
    likeError.value =
      error?.response?.data?.error ||
      'Não consegui curtir o comentário agora. Tente de novo.';
  }
};

// Chamar no DM: só conversa TikTok comentário, clique manual da atendente,
// nunca automático. Modal com texto editável aprovado; a DM nasce em
// conversa separada, nada é postado no comentário.
const DM_INVITE_DEFAULT_TEXT =
  'Oi! Seja bem-vinda. Vi seu comentário e te chamei aqui no DM para te atender melhor.';
const dmInviteOpen = ref(false);
const dmInviteText = ref(DM_INVITE_DEFAULT_TEXT);
const dmInviteState = ref(null); // null | 'sending' | 'sent' | 'error'
const dmInviteError = ref('');
const openDmInvite = () => {
  dmInviteError.value = '';
  dmInviteOpen.value = true;
};
const sendDmInvite = async () => {
  if (dmInviteState.value === 'sending' || dmInviteState.value === 'sent') return;
  dmInviteState.value = 'sending';
  dmInviteError.value = '';
  try {
    await window.axios.post(
      `/api/v1/accounts/${accountId.value}/conversations/${props.chat.id}/tiktok_dm_invite`,
      { text: dmInviteText.value.trim() }
    );
    dmInviteState.value = 'sent';
    dmInviteOpen.value = false;
  } catch (error) {
    dmInviteState.value = 'error';
    dmInviteError.value =
      error?.response?.data?.error ||
      'Não consegui chamar no DM agora. Tente de novo.';
  }
};

// Ação combinada: responder + chamar no DM + curtir, num clique manual só,
// com os dois textos editáveis aprovados no modal. No servidor a ordem
// segura é curtir → responder o comentário → chamar no DM; falha parcial
// mostra o passo e o motivo, e tentar de novo não repete o concluído.
const comboOpen = ref(false);
const comboReplyText = ref('');
const comboDmText = ref(DM_INVITE_DEFAULT_TEXT);
const comboState = ref(null); // null | 'sending' | 'done' | 'error'
const comboSteps = ref(null);
const comboError = ref('');
const openCombo = () => {
  comboError.value = '';
  comboSteps.value = tiktokOrigin.value?.comboSteps || null;
  comboReplyText.value =
    tiktokOrigin.value?.comboReplyText ||
    `${tiktokOrigin.value?.mention || ''} Oi! Te chamei no DM para te atender melhor.`.trim();
  comboDmText.value = tiktokOrigin.value?.comboDmText || DM_INVITE_DEFAULT_TEXT;
  comboOpen.value = true;
};
const comboStepLabel = (step, doneLabel, waitingLabel) => {
  const value = comboSteps.value?.[step];
  if (value === 'liked' || value === 'sent') return `✅ ${doneLabel}`;
  if (value === 'pending') return `⚠️ ${doneLabel} — faltou, tentar de novo retoma daqui`;
  return `⏳ ${waitingLabel}`;
};
const sendCombo = async () => {
  if (comboState.value === 'sending' || comboState.value === 'done') return;
  comboState.value = 'sending';
  comboError.value = '';
  try {
    const { data } = await window.axios.post(
      `/api/v1/accounts/${accountId.value}/conversations/${props.chat.id}/tiktok_comment_combo`,
      {
        reply_text: comboReplyText.value.trim(),
        dm_text: comboDmText.value.trim(),
      }
    );
    comboSteps.value = data.steps;
    comboState.value = 'done';
    likeState.value = 'liked';
    dmInviteState.value = 'sent';
    comboOpen.value = false;
  } catch (error) {
    comboState.value = 'error';
    comboSteps.value = error?.response?.data?.steps || comboSteps.value;
    if (comboSteps.value?.like === 'liked') likeState.value = 'liked';
    if (comboSteps.value?.dm === 'sent') dmInviteState.value = 'sent';
    comboError.value =
      error?.response?.data?.error ||
      'Não consegui concluir agora. O que já foi feito não se repete — tente de novo.';
  }
};

const inbox = computed(() => {
  const { inbox_id: inboxId } = props.chat;
  return store.getters['inboxes/getInbox'](inboxId);
});

const hasMultipleInboxes = computed(
  () => store.getters['inboxes/getInboxes'].length > 1
);

const hasSlaPolicyId = computed(
  () => props.chat?.applied_sla?.id && !currentContact.value?.blocked
);

const copyConversationId = async () => {
  try {
    await copyTextToClipboard(String(props.chat.id));
    useAlert(t('CONVERSATION.HEADER.COPY_ID_SUCCESS'));
  } catch (error) {
    // Ignore clipboard errors.
  }
};
</script>

<template>
  <div
    ref="conversationHeader"
    class="flex flex-row gap-2 items-center justify-between flex-1 w-full min-w-0 px-2 py-2 h-14 sm:flex-col sm:gap-3 sm:px-3 sm:pt-3 sm:pb-2 sm:h-24 xl:flex-row xl:h-12"
  >
    <div
      class="flex items-center justify-start flex-1 max-w-full min-w-0 sm:w-full sm:flex-none xl:w-auto xl:flex-1"
    >
      <BackButton
        v-if="showBackButton"
        :back-url="backButtonUrl"
        :badge-count="backListCount"
        :accessible-label="backListLabel"
        mobile-icon-only
        class="ltr:mr-1 rtl:ml-1"
      />
      <Avatar
        :name="conversationTitle"
        :src="conversationAvatarSrc"
        :size="32"
        rounded-full
        :status="currentContact.availability_status"
        hide-offline-status
      />
      <div
        class="flex flex-col items-start min-w-0 ml-2 overflow-hidden rtl:ml-0 rtl:mr-2"
      >
        <div class="flex flex-row items-center max-w-full gap-1 p-0 m-0">
          <span
            class="text-sm font-medium truncate leading-tight text-n-slate-12"
          >
            {{ conversationTitle }}
          </span>
          <fluent-icon
            v-if="!isHMACVerified"
            v-tooltip="$t('CONVERSATION.UNVERIFIED_SESSION')"
            size="14"
            class="text-n-amber-10 my-0 mx-0 min-w-[14px] flex-shrink-0"
            icon="warning"
          />
        </div>

        <div
          class="flex items-center gap-1 overflow-hidden text-xs conversation--header--actions text-n-slate-11 text-ellipsis whitespace-nowrap"
        >
          <button
            type="button"
            class="truncate text-label-small text-n-slate-11 hover:text-n-slate-12 !p-0 cursor-pointer"
            @click="copyConversationId"
          >
            {{ `#${chat.id}` }}
          </button>
          <span>•</span>
          <InboxName :inbox="inbox" class="!mx-0" />
          <span v-if="chat.group && chat.group_contacts_count">•</span>
          <span v-if="chat.group && chat.group_contacts_count">
            {{ chat.group_contacts_count }}
            {{ t('CONVERSATION.GROUP.MEMBERS') }}
          </span>
          <template v-if="tiktokOrigin">
            <span>•</span>
            <a
              v-if="tiktokOrigin.openUrl"
              :href="tiktokOrigin.openUrl"
              target="_blank"
              rel="noopener noreferrer"
              class="font-medium hover:text-n-slate-12"
              :title="tiktokOrigin.openLabel"
              :aria-label="tiktokOrigin.openLabel"
            >
              ♪ tiktok
            </a>
            <span v-if="tiktokOrigin.openUrl && tiktokOrigin.mention">•</span>
            <span v-if="tiktokOrigin.mention">{{ tiktokOrigin.mention }}</span>
            <span v-if="tiktokOrigin.mention && tiktokOrigin.fieldLabel">•</span>
            <span
              v-if="tiktokOrigin.fieldLabel"
              class="px-1.5 py-0.5 rounded-full font-semibold"
              :class="
                tiktokOrigin.isComment
                  ? 'bg-n-amber-3 text-n-amber-11'
                  : 'bg-n-teal-3 text-n-teal-11'
              "
            >
              {{ tiktokOrigin.fieldLabel }}
            </span>

            <button
              v-if="tiktokOrigin.isComment"
              type="button"
              class="px-1.5 py-0.5 rounded-full font-semibold cursor-pointer disabled:cursor-default"
              :class="
                likeState === 'liked' || tiktokOrigin.commentLiked
                  ? 'bg-n-ruby-3 text-n-ruby-11'
                  : 'bg-n-alpha-2 text-n-slate-11 hover:text-n-slate-12'
              "
              :disabled="
                likeState === 'liking' ||
                likeState === 'liked' ||
                tiktokOrigin.commentLiked
              "
              :title="likeError || undefined"
              @click="likeComment"
            >
              {{
                likeState === 'liked' || tiktokOrigin.commentLiked
                  ? '❤️ Curtido'
                  : likeState === 'liking'
                    ? 'Curtindo…'
                    : likeState === 'error'
                      ? '🤍 Tentar curtir de novo'
                      : '🤍 Curtir comentário'
              }}
            </button>
            <span v-if="likeError" class="text-n-ruby-11">{{ likeError }}</span>
            <button
              v-if="tiktokOrigin.isComment"
              type="button"
              class="px-1.5 py-0.5 rounded-full font-semibold cursor-pointer disabled:cursor-default"
              :class="
                dmInviteState === 'sent' || tiktokOrigin.dmInviteSent
                  ? 'bg-n-teal-3 text-n-teal-11'
                  : 'bg-n-violet-3 text-n-violet-11 hover:text-n-slate-12'
              "
              :disabled="
                dmInviteState === 'sending' ||
                dmInviteState === 'sent' ||
                tiktokOrigin.dmInviteSent
              "
              @click="openDmInvite"
            >
              {{
                dmInviteState === 'sent' || tiktokOrigin.dmInviteSent
                  ? '✉️ Chamado no DM'
                  : dmInviteState === 'error'
                    ? '✉️ Tentar chamar de novo'
                    : '✉️ Chamar no DM'
              }}
            </button>

            <button
              v-if="tiktokOrigin.isComment"
              type="button"
              class="px-1.5 py-0.5 rounded-full font-semibold cursor-pointer disabled:cursor-default"
              :class="
                comboState === 'done' || tiktokOrigin.comboDone
                  ? 'bg-n-teal-3 text-n-teal-11'
                  : 'bg-n-amber-3 text-n-amber-11 hover:text-n-slate-12'
              "
              :disabled="
                comboState === 'sending' ||
                comboState === 'done' ||
                tiktokOrigin.comboDone
              "
              @click="openCombo"
            >
              {{
                comboState === 'done' || tiktokOrigin.comboDone
                  ? '✅ Respondido + curtido + chamado no DM'
                  : comboState === 'error'
                    ? '⚡ Tentar de novo sem repetir'
                    : '⚡ Responder + chamar no DM + curtir'
              }}
            </button>
            <template v-if="tiktokOrigin.videoTitle">
              <span>•</span>
              <a
                v-if="tiktokOrigin.videoUrl"
                :href="tiktokOrigin.videoUrl"
                target="_blank"
                rel="noopener noreferrer"
                class="truncate hover:text-n-slate-12"
              >
                {{ tiktokOrigin.videoTitle }}
              </a>
              <span v-else class="truncate">
                {{ tiktokOrigin.videoTitle }}
              </span>
            </template>
          </template>
          <span v-if="isSnoozed">•</span>
          <span v-if="isSnoozed" class="font-medium text-n-amber-10">
            {{ snoozedDisplayText }}
          </span>
        </div>
      </div>
    </div>
    <div
      class="flex flex-row items-center justify-end flex-shrink-0 gap-1 w-auto header-actions-wrap sm:w-full sm:justify-start sm:gap-2 xl:w-auto xl:justify-end"
    >
      <SLACardLabel
        v-if="hasSlaPolicyId"
        :chat="chat"
        show-extended-info
        :parent-width="width"
        class="hidden md:flex"
      />
      <ConversationCallButton :inbox="inbox" :chat="currentChat" />
      <MoreActions :conversation-id="currentChat.id" />
      <slot name="actions" />
    </div>

    <Teleport to="body">
      <div
        v-if="dmInviteOpen"
        class="fixed inset-0 z-50 flex items-center justify-center bg-black/50 px-4"
        @click.self="dmInviteOpen = false"
      >
        <div class="w-full max-w-md rounded-2xl bg-n-solid-2 p-5 shadow-xl">
          <h3 class="text-base font-semibold text-n-slate-12">
            Chamar {{ tiktokOrigin?.mention }} no DM
          </h3>
          <p class="mt-1 text-sm text-n-slate-11">
            A mensagem vai para o DM dela, em conversa separada. Nada é
            postado no comentário e nada sai sem você clicar em enviar.
          </p>
          <textarea
            v-model="dmInviteText"
            rows="4"
            maxlength="150"
            class="mt-3 w-full rounded-xl border border-n-weak bg-n-alpha-2 p-3 text-sm text-n-slate-12"
          />
          <div class="mt-1 text-right text-xs text-n-slate-11">
            {{ dmInviteText.length }}/150
          </div>
          <p v-if="dmInviteError" class="mt-2 text-sm text-n-ruby-11">
            {{ dmInviteError }}
          </p>
          <div class="mt-4 flex justify-end gap-2">
            <button
              type="button"
              class="px-3 py-1.5 rounded-full font-semibold bg-n-alpha-2 text-n-slate-11"
              :disabled="dmInviteState === 'sending'"
              @click="dmInviteOpen = false"
            >
              Cancelar
            </button>
            <button
              type="button"
              class="px-3 py-1.5 rounded-full font-semibold bg-n-violet-9 text-white disabled:opacity-60"
              :disabled="
                dmInviteState === 'sending' || !dmInviteText.trim()
              "
              @click="sendDmInvite"
            >
              {{
                dmInviteState === 'sending'
                  ? 'Enviando…'
                  : dmInviteState === 'error'
                    ? 'Tentar de novo'
                    : 'Enviar no DM'
              }}
            </button>
          </div>
        </div>
      </div>

      <div
        v-if="comboOpen"
        class="fixed inset-0 z-50 flex items-center justify-center bg-black/50 px-4"
        @click.self="comboOpen = false"
      >
        <div
          class="w-full max-w-md max-h-[90vh] overflow-y-auto rounded-2xl bg-n-solid-2 p-5 shadow-xl"
        >
          <h3 class="text-base font-semibold text-n-slate-12">
            Responder + chamar no DM + curtir
          </h3>
          <p class="mt-1 text-sm text-n-slate-11">
            Num clique só, nesta ordem segura: 1) curtir o comentário,
            2) responder o comentário de {{ tiktokOrigin?.mention }},
            3) chamar no DM em conversa separada. Nada sai sem você clicar
            em fazer agora. Se um passo falhar, os seguintes esperam e
            tentar de novo não repete o que já foi feito.
          </p>
          <ul class="mt-3 space-y-1 text-sm text-n-slate-11">
            <li>{{ comboStepLabel('like', 'Curtido', 'Curtir o comentário') }}</li>
            <li>{{ comboStepLabel('reply', 'Comentário respondido', 'Responder o comentário') }}</li>
            <li>{{ comboStepLabel('dm', 'Chamado no DM', 'Chamar no DM') }}</li>
          </ul>
          <label class="mt-4 block text-sm font-semibold text-n-slate-12">
            Resposta no comentário
          </label>
          <textarea
            v-model="comboReplyText"
            rows="3"
            maxlength="150"
            class="mt-1 w-full rounded-xl border border-n-weak bg-n-alpha-2 p-3 text-sm text-n-slate-12"
          />
          <div class="mt-1 text-right text-xs text-n-slate-11">
            {{ comboReplyText.length }}/150
          </div>
          <label class="mt-3 block text-sm font-semibold text-n-slate-12">
            Mensagem no DM
          </label>
          <textarea
            v-model="comboDmText"
            rows="3"
            maxlength="150"
            class="mt-1 w-full rounded-xl border border-n-weak bg-n-alpha-2 p-3 text-sm text-n-slate-12"
          />
          <div class="mt-1 text-right text-xs text-n-slate-11">
            {{ comboDmText.length }}/150
          </div>
          <p v-if="comboError" class="mt-2 text-sm text-n-ruby-11">
            {{ comboError }}
          </p>
          <div class="mt-4 flex justify-end gap-2">
            <button
              type="button"
              class="px-3 py-1.5 rounded-full font-semibold bg-n-alpha-2 text-n-slate-11"
              :disabled="comboState === 'sending'"
              @click="comboOpen = false"
            >
              Cancelar
            </button>
            <button
              type="button"
              class="px-3 py-1.5 rounded-full font-semibold bg-n-amber-9 text-white disabled:opacity-60"
              :disabled="
                comboState === 'sending' ||
                !comboReplyText.trim() ||
                !comboDmText.trim()
              "
              @click="sendCombo"
            >
              {{
                comboState === 'sending'
                  ? 'Fazendo…'
                  : comboState === 'error'
                    ? 'Tentar de novo sem repetir'
                    : 'Fazer agora'
              }}
            </button>
          </div>
        </div>
      </div>
    </Teleport>
  </div>
</template>
