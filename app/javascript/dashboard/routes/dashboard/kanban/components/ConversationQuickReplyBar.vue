<script setup>
// Linha de resposta rápida direto no card do Leads: resposta pequena
// sem abrir a janela suspensa. Recolhida é só uma linha discreta no
// rodapé do card; clicou, abre campo pequeno + emoji + áudio +
// figurinha + enviar, reusando as mesmas peças e o mesmo caminho de
// envio da janela suspensa (MessageApi.create na conversa do card).
import {
  ref,
  computed,
  nextTick,
  onUnmounted,
  defineAsyncComponent,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { vOnClickOutside } from '@vueuse/components';
import { useAlert } from 'dashboard/composables';
import { useInbox } from 'dashboard/composables/useInbox';
import { useFileUpload } from 'dashboard/composables/useFileUpload';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { AUDIO_FORMATS } from 'shared/constants/messages';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import {
  getMessageVariables,
  getUndefinedVariablesInMessage,
  replaceVariablesInMessage,
} from '@chatwoot/utils';
import {
  appendSignature,
  getEffectiveChannelType,
  getAgentVariables,
  getContactVariables,
} from 'dashboard/helper/editorHelper';
import MessageApi from 'dashboard/api/inbox/message';
import AudioRecorder from 'dashboard/components/widgets/WootWriter/AudioRecorder.vue';
import AudioRecorderControls from 'dashboard/components/widgets/WootWriter/AudioRecorderControls.vue';
import StickerPickerDialog from 'dashboard/components-next/whatsapp/StickerPickerDialog.vue';

const EmojiIconPicker = defineAsyncComponent(
  () =>
    import('dashboard/components-next/emoji-icon-picker/EmojiIconPicker.vue')
);

const props = defineProps({
  conversation: {
    type: Object,
    required: true,
  },
  inbox: {
    type: Object,
    default: null,
  },
});

// conversation-updated: mesmo formato da janela suspensa, para o
// quadro atualizar só este card (prévia, não lidas, esperando).
const emit = defineEmits(['conversation-updated']);

const { t } = useI18n();
const store = useStore();
const { fetchSignatureFlagFromUISettings } = useUISettings();

// Hover com intenção: passar o mouse por cima NÃO abre na hora (atrapalha
// até para arrastar o card). Só abre se o mouse ficar parado sobre a
// linha "Responder..." por este tempo; clique/toque abre na hora.
const HOVER_INTENT_DELAY_MS = 800;

const expanded = ref(false);
const replyText = ref('');
const inputRef = ref(null);
const isSending = ref(false);
const showEmojiPicker = ref(false);
const showStickerPicker = ref(false);

const sender = computed(() => props.conversation.meta?.sender || {});
const channelType = computed(
  () => props.inbox?.channel_type || props.conversation.meta?.channel || ''
);
const inboxProvider = computed(() => props.inbox?.provider || '');
const isAUnoapiChannel = computed(
  () =>
    channelType.value === INBOX_TYPES.WHATSAPP &&
    inboxProvider.value === 'unoapi'
);
const isANotificaMeChannel = computed(
  () => channelType.value === INBOX_TYPES.NOTIFICA_ME
);

const {
  isAWhatsAppChannel,
  isAWhatsAppCloudChannel,
  isATelegramChannel,
  isAPIInbox,
} = useInbox(props.conversation.inbox_id);

// Fora da janela de resposta (ex.: 24h do WhatsApp) a resposta rápida
// não aparece: template e nota continuam na janela suspensa, igual à
// regra do editor de lá.
const canQuickReply = computed(() => props.conversation.can_reply !== false);
const showStickerButton = computed(
  () => isAWhatsAppCloudChannel.value || isAUnoapiChannel.value
);
// Formato igual ao da janela suspensa/ReplyBox.
const audioRecordFormat = computed(() => {
  if (isAWhatsAppCloudChannel.value) return AUDIO_FORMATS.OGG;
  if (
    isAWhatsAppChannel.value ||
    isATelegramChannel.value ||
    isANotificaMeChannel.value ||
    isAPIInbox.value
  ) {
    return AUDIO_FORMATS.MP3;
  }
  return AUDIO_FORMATS.WAV;
});

let hoverIntentTimer = null;
const cancelHoverIntent = () => {
  if (hoverIntentTimer) clearTimeout(hoverIntentTimer);
  hoverIntentTimer = null;
};
const expand = () => {
  cancelHoverIntent();
  expanded.value = true;
  nextTick(() => inputRef.value?.focus());
};
// Mouse parado sobre a linha abre; mouse só de passagem (movendo) ou
// saindo da linha cancela. Começar a arrastar (pointerdown) também
// cancela, para nunca abrir no meio do arraste. Toque não usa hover:
// abre no clique, como antes.
const scheduleHoverIntent = event => {
  if (event.pointerType !== 'mouse' || expanded.value) return;
  cancelHoverIntent();
  hoverIntentTimer = setTimeout(expand, HOVER_INTENT_DELAY_MS);
};
onUnmounted(cancelHoverIntent);
const collapseIfIdle = () => {
  if (
    !replyText.value.trim() &&
    !isRecordingAudio.value &&
    !showEmojiPicker.value &&
    !isSending.value
  ) {
    expanded.value = false;
  }
};

// Assinatura e variáveis {{contact.name}}: mesmas regras da janela
// suspensa, para a resposta sair igual à da tela de conversas.
const currentUser = computed(() => store.getters.getCurrentUser || {});
const messageSignature = computed(
  () => store.getters.getMessageSignature || ''
);
const sendWithSignature = computed(() => {
  if (isAUnoapiChannel.value || !messageSignature.value) return false;
  const channel = isAUnoapiChannel.value
    ? `${channelType.value} Unoapi`
    : channelType.value;
  return fetchSignatureFlagFromUISettings(channel, false);
});
const messageVariables = computed(() => ({
  ...getMessageVariables({
    conversation: props.conversation,
    contact: sender.value,
    inbox: props.inbox,
  }),
  ...getContactVariables(sender.value),
  ...getAgentVariables(currentUser.value),
}));

// "Digitando" para o contato, igual ao compositor.
let typingOn = false;
let typingOffTimer = null;
const toggleTyping = status => {
  store.dispatch('conversationTypingStatus/toggleTyping', {
    status,
    conversationId: props.conversation.id,
    isPrivate: false,
  });
};
const onInput = () => {
  if (!typingOn) {
    typingOn = true;
    toggleTyping('on');
  }
  if (typingOffTimer) clearTimeout(typingOffTimer);
  typingOffTimer = setTimeout(() => {
    typingOn = false;
    toggleTyping('off');
  }, 4000);
};
const stopTyping = () => {
  if (typingOffTimer) clearTimeout(typingOffTimer);
  if (typingOn) {
    typingOn = false;
    toggleTyping('off');
  }
};
onUnmounted(stopTyping);

const emitCardPreview = message => {
  if (!message || message.private || message.message_type === 2) return;
  const now = Math.floor(Date.now() / 1000);
  emit('conversation-updated', {
    id: props.conversation.id,
    unread_count: 0,
    last_activity_at: now,
    timestamp: now,
    messages: [message],
    last_non_activity_message: message,
    waiting_since: 0,
    ...(props.conversation.first_reply_created_at
      ? {}
      : { first_reply_created_at: now }),
  });
};

const sendPayload = async payload => {
  const { data } = await MessageApi.create(payload);
  if (data?.id) emitCardPreview(data);
  return data;
};

const onSendText = async () => {
  const text = replyText.value.trim();
  if (!text || isSending.value) return;
  if (
    getUndefinedVariablesInMessage({
      message: text,
      variables: messageVariables.value,
    }).length > 0
  ) {
    useAlert(t('KANBAN.QUICK_REPLY_UNDEFINED_VARIABLE'));
    return;
  }
  isSending.value = true;
  try {
    let message = replaceVariablesInMessage({
      message: text,
      variables: messageVariables.value,
    });
    if (sendWithSignature.value) {
      message = appendSignature(
        message,
        messageSignature.value,
        getEffectiveChannelType(channelType.value, props.inbox?.medium || '')
      );
    }
    await sendPayload({
      conversationId: props.conversation.id,
      message,
      private: false,
    });
    replyText.value = '';
    showEmojiPicker.value = false;
    stopTyping();
    expanded.value = false;
  } catch (error) {
    // Texto continua no campo para tentar de novo.
    useAlert(t('KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_SEND_ERROR'));
  } finally {
    isSending.value = false;
  }
};

const onEmojiSelect = ({ value }) => {
  const emoji = value || '';
  const input = inputRef.value;
  if (!input) {
    replyText.value += emoji;
    return;
  }
  const start = input.selectionStart ?? replyText.value.length;
  const end = input.selectionEnd ?? replyText.value.length;
  replyText.value =
    replyText.value.slice(0, start) + emoji + replyText.value.slice(end);
  nextTick(() => {
    input.focus();
    input.selectionStart = input.selectionEnd = start + emoji.length;
  });
};

const sendSticker = async sticker => {
  showStickerPicker.value = false;
  if (isSending.value) return;
  isSending.value = true;
  try {
    await sendPayload({
      conversationId: props.conversation.id,
      message: '',
      contentType: 'sticker',
      contentAttributes: {
        sticker_id: sticker.id,
        sticker_url: sticker.file_url,
      },
      private: false,
    });
    expanded.value = false;
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_SEND_ERROR'));
  } finally {
    isSending.value = false;
  }
};

// Áudio: mesmo gravador da janela suspensa, play/pause no meio da
// barra. O arquivo sobe pelo mesmo useFileUpload e é enviado como
// mensagem de voz na conversa do card.
const isRecordingAudio = ref(false);
const recordingAudioState = ref('');
const recordingAudioDurationText = ref('00:00');
const hasRecordedAudio = ref(false);
const isRecordedAudioUploadPending = ref(false);
const sendRecordedAudioAfterUpload = ref(false);
const audioRecorderRef = ref(null);
const recordedAttachment = ref(null);

const globalConfig = computed(() => store.getters['globalConfig/get'] || {});
const attachFile = ({ blob, file }) => {
  recordedAttachment.value = {
    resource: blob || file,
    blobSignedId: blob ? blob.signed_id : undefined,
  };
  return true;
};
const { onFileUpload } = useFileUpload({
  attachFile,
  inbox: computed(() => props.inbox),
  isPrivateNote: computed(() => false),
  conversationId: props.conversation.id,
  isUnoapiChannel: isAUnoapiChannel,
});

const resetAudioRecorder = () => {
  recordingAudioDurationText.value = '00:00';
  isRecordingAudio.value = false;
  recordingAudioState.value = '';
  hasRecordedAudio.value = false;
  isRecordedAudioUploadPending.value = false;
  sendRecordedAudioAfterUpload.value = false;
  recordedAttachment.value = null;
};
const startAudioRecorder = () => {
  expanded.value = true;
  isRecordingAudio.value = true;
};
const cancelAudioRecorder = () => resetAudioRecorder();
const restartAudioRecorder = () => {
  resetAudioRecorder();
  nextTick(() => {
    isRecordingAudio.value = true;
  });
};
const toggleAudioRecorderPlayPause = action => {
  if (!audioRecorderRef.value) return;
  // Botões agrupados: pausar, continuar gravando e ouvir. Ouvir com
  // a gravação pausada encerra a gravação e toca a prévia.
  if (action === 'pause') {
    audioRecorderRef.value.pauseRecording();
  } else if (action === 'resume') {
    audioRecorderRef.value.resumeRecording();
  } else if (action === 'listen') {
    if (recordingAudioState.value === 'recording-paused') {
      audioRecorderRef.value.stopAndPreview();
    } else {
      audioRecorderRef.value.playPause();
    }
  } else if (recordingAudioState.value === 'recording-paused') {
    audioRecorderRef.value.resumeRecording();
  } else if (!recordingAudioState.value) {
    audioRecorderRef.value.pauseRecording();
  } else {
    audioRecorderRef.value.playPause();
  }
};

const sendRecordedAudio = async () => {
  if (!recordedAttachment.value || isSending.value) return;
  isSending.value = true;
  try {
    const fileValue = globalConfig.value.directUploadsEnabled
      ? recordedAttachment.value.blobSignedId
      : recordedAttachment.value.resource.file;
    await sendPayload({
      conversationId: props.conversation.id,
      message: '',
      private: false,
      files: [fileValue],
      isVoiceMessage: true,
    });
    resetAudioRecorder();
    expanded.value = false;
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_SEND_ERROR'));
  } finally {
    isSending.value = false;
  }
};

const onFinishRecorder = async file => {
  recordingAudioState.value = 'stopped';
  hasRecordedAudio.value = true;
  if (!file) {
    hasRecordedAudio.value = false;
    return;
  }
  isRecordedAudioUploadPending.value = true;
  const wasAttached = await onFileUpload({ ...file, isRecordedAudio: true });
  isRecordedAudioUploadPending.value = false;
  if (!wasAttached) {
    hasRecordedAudio.value = false;
    sendRecordedAudioAfterUpload.value = false;
    return;
  }
  if (sendRecordedAudioAfterUpload.value) {
    sendRecordedAudioAfterUpload.value = false;
    sendRecordedAudio();
  }
};
const onAudioRecorderError = () => {
  resetAudioRecorder();
  useAlert(t('CONVERSATION.REPLYBOX.TIP_AUDIORECORDER_ERROR'));
};
const onSendAudio = () => {
  if (!recordingAudioState.value || recordingAudioState.value === 'recording-paused') {
    sendRecordedAudioAfterUpload.value = true;
    audioRecorderRef.value?.stopRecording();
    return;
  }
  if (hasRecordedAudio.value && isRecordedAudioUploadPending.value) {
    sendRecordedAudioAfterUpload.value = true;
    return;
  }
  sendRecordedAudio();
};
</script>

<template>
  <!-- Interagir com a linha não arrasta o card nem abre a janela:
    pointerdown/click parados aqui. -->
  <div
    v-if="canQuickReply"
    class="leads-no-drag mt-2 border-t border-slate-200 pt-2 dark:border-slate-700"
    @pointerdown.stop
    @mousedown.stop
    @touchstart.stop
    @click.stop
    @keydown.enter.stop
  >
    <button
      v-if="!expanded"
      type="button"
      class="flex min-h-9 w-full items-center gap-2 rounded-lg px-2 text-left text-sm text-slate-400 transition hover:bg-slate-100 hover:text-slate-600 dark:text-slate-500 dark:hover:bg-slate-700/60 dark:hover:text-slate-300"
      @pointerenter="scheduleHoverIntent"
      @pointermove="scheduleHoverIntent"
      @pointerleave="cancelHoverIntent"
      @pointerdown="cancelHoverIntent"
      @click="expand"
    >
      <span class="i-lucide-reply size-4 shrink-0" />
      <span class="truncate">{{ t('KANBAN.QUICK_REPLY_PLACEHOLDER') }}</span>
    </button>

    <!-- Gravando: lixeira e tempo juntos de um lado, onda,
      pausar/continuar/ouvir agrupados e a setinha de enviar sempre
      colorida no canto. -->
    <div
      v-else-if="isRecordingAudio"
      class="relative flex items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-1.5 py-1 dark:border-slate-600 dark:bg-slate-800"
    >
      <button
        type="button"
        :title="t('CONVERSATION.REPLYBOX.COMPACT.DISCARD_AUDIO')"
        class="flex size-9 shrink-0 items-center justify-center rounded-lg text-red-500 hover:bg-red-50 dark:hover:bg-red-900/30"
        @click="cancelAudioRecorder"
      >
        <span class="i-ph-trash size-5" />
      </button>
      <span
        class="shrink-0 text-sm tabular-nums text-slate-700 dark:text-slate-200"
      >
        {{ recordingAudioDurationText || '00:00' }}
      </span>
      <div class="min-w-0 flex-1">
        <AudioRecorder
          ref="audioRecorderRef"
          :audio-record-format="audioRecordFormat"
          :height="32"
          @recorder-progress-changed="
            duration => (recordingAudioDurationText = duration)
          "
          @finish-record="onFinishRecorder"
          @record-error="onAudioRecorderError"
          @play="recordingAudioState = 'playing'"
          @pause="recordingAudioState = 'paused'"
          @record-paused="recordingAudioState = 'recording-paused'"
          @record-resumed="recordingAudioState = ''"
        />
      </div>
      <AudioRecorderControls
        :recording-audio-state="recordingAudioState"
        @pause-recording="toggleAudioRecorderPlayPause('pause')"
        @resume-recording="toggleAudioRecorderPlayPause('resume')"
        @listen-preview="toggleAudioRecorderPlayPause('listen')"
      />
      <button
        v-if="
          ['stopped', 'paused', 'playing'].includes(recordingAudioState)
        "
        type="button"
        :title="t('CONVERSATION.REPLYBOX.COMPACT.RECORD_AGAIN')"
        class="flex size-9 shrink-0 items-center justify-center rounded-lg text-red-500 hover:bg-red-50 dark:hover:bg-red-900/30"
        @click="restartAudioRecorder"
      >
        <span class="i-ph-microphone size-5" />
      </button>
      <button
        type="button"
        :title="t('CONVERSATION.REPLYBOX.SEND')"
        :disabled="isSending || sendRecordedAudioAfterUpload"
        class="flex size-9 shrink-0 items-center justify-center rounded-full bg-woot-500 text-white hover:bg-woot-600 disabled:opacity-50"
        @click="onSendAudio"
      >
        <span class="i-lucide-send size-4" />
      </button>
    </div>

    <div v-else class="flex items-center gap-1">
      <div
        class="relative shrink-0"
        v-on-click-outside="() => (showEmojiPicker = false)"
      >
        <button
          type="button"
          :title="t('CONVERSATION.REPLYBOX.TIP_EMOJI_ICON')"
          class="flex size-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-700"
          @click="showEmojiPicker = !showEmojiPicker"
        >
          <span class="i-lucide-smile size-5" />
        </button>
        <EmojiIconPicker
          v-if="showEmojiPicker"
          mode="emoji"
          class="absolute bottom-full left-0 z-30 mb-2 !w-72 max-w-[85vw]"
          @select="onEmojiSelect"
        />
      </div>
      <input
        ref="inputRef"
        v-model="replyText"
        type="text"
        :placeholder="t('KANBAN.QUICK_REPLY_PLACEHOLDER')"
        class="h-9 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-2.5 text-sm text-slate-900 outline-none focus:border-violet-400 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
        @input="onInput"
        @blur="collapseIfIdle"
        @keydown.enter.prevent="onSendText"
        @keydown.esc="collapseIfIdle"
      />
      <button
        type="button"
        :title="t('CONVERSATION.REPLYBOX.TIP_AUDIORECORDER_ICON')"
        class="flex size-9 shrink-0 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-700"
        @click="startAudioRecorder"
      >
        <span class="i-lucide-mic size-5" />
      </button>
      <button
        v-if="showStickerButton"
        type="button"
        :title="t('CONVERSATION.REPLYBOX.TIP_STICKER_ICON')"
        class="flex size-9 shrink-0 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-700"
        @click="showStickerPicker = true"
      >
        <span class="i-lucide-sticker size-5" />
      </button>
      <button
        type="button"
        :title="t('CONVERSATION.REPLYBOX.SEND')"
        :disabled="!replyText.trim() || isSending"
        class="flex size-9 shrink-0 items-center justify-center rounded-full bg-woot-500 text-white hover:bg-woot-600 disabled:opacity-50"
        @click="onSendText"
      >
        <span class="i-lucide-send size-4" />
      </button>
    </div>

    <StickerPickerDialog
      v-if="showStickerButton"
      :show="showStickerPicker"
      :inbox-id="conversation.inbox_id"
      @close="showStickerPicker = false"
      @send="sendSticker"
    />
  </div>
</template>
