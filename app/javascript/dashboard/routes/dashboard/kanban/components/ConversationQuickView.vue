<script setup>
import {
  ref,
  computed,
  watch,
  onMounted,
  onUnmounted,
  nextTick,
  defineAsyncComponent,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { vOnClickOutside } from '@vueuse/components';
import { useAlert } from 'dashboard/composables';
import { useUISettings } from 'dashboard/composables/useUISettings';
import {
  useInbox,
  INBOX_FEATURES,
  INBOX_FEATURE_MAP,
} from 'dashboard/composables/useInbox';
import { useFileUpload } from 'dashboard/composables/useFileUpload';
import {
  CONVERSATION_STATUS,
  CONVERSATION_PRIORITY,
  AUDIO_FORMATS,
} from 'shared/constants/messages';
import { MESSAGE_MAX_LENGTH } from 'shared/helpers/MessageTypeHelper';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';
import {
  getAllowedFileTypesByChannel,
  getMessageVariables,
  getUndefinedVariablesInMessage,
  replaceVariablesInMessage,
  trimContent,
  debounce,
} from '@chatwoot/utils';
import {
  appendSignature,
  removeSignature,
  getEffectiveChannelType,
  getAgentVariables,
  getContactVariables,
} from 'dashboard/helper/editorHelper';
import {
  createPendingMessage,
  getTypingUsersText,
} from 'dashboard/helper/commons';
import MessageApi from 'dashboard/api/inbox/message';
import ConversationApi from 'dashboard/api/inbox/conversation';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import MessageList from 'dashboard/components-next/message/MessageList.vue';
import AudioRecorder from 'dashboard/components/widgets/WootWriter/AudioRecorder.vue';
import AudioRecorderControls from 'dashboard/components/widgets/WootWriter/AudioRecorderControls.vue';
import { REPLY_EDITOR_MODES } from 'dashboard/components/widgets/WootWriter/constants';
import AttachmentsPreview from 'dashboard/components/widgets/AttachmentsPreview.vue';
import ReplyToMessage from 'dashboard/components/widgets/conversation/ReplyToMessage.vue';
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

// conversation-updated: só os campos que mudaram, para o quadro
// atualizar só este card (sem recarregar tudo e sem piscar).
const emit = defineEmits(['close', 'conversation-updated', 'open-full']);

const { t } = useI18n();
const store = useStore();
const {
  isEditorHotKeyEnabled,
  fetchSignatureFlagFromUISettings,
  setSignatureFlagForInbox,
} = useUISettings();

// Configuração global do Super Admin (custom_branding ->
// CONVERSATION_STYLE_CSS): a tela da conversa aplica esse valor na lista
// de mensagens (MessagesView.vue). Ligar o mesmo valor aqui faz o fundo
// que ela configurou valer também na tela suspensa.
const globalConfig = computed(() => store.getters['globalConfig/get'] || {});
const currentUser = computed(() => store.getters.getCurrentUser || {});

const dialogRef = ref(null);
const messageListRef = ref(null);
const replyTextarea = ref(null);
const fileInput = ref(null);
const audioRecorderRef = ref(null);
const messages = ref([]);
const isLoadingMessages = ref(true);
const isActing = ref(false);
const replyText = ref('');
const currentPriority = ref(props.conversation.priority || null);
const currentStatus = ref(
  props.conversation.status || CONVERSATION_STATUS.OPEN
);

const sender = computed(() => props.conversation.meta?.sender || {});
const contactName = computed(() => sender.value.name || '');
const inboxLabel = computed(() => props.inbox?.name || '');
const channelInbox = computed(
  () =>
    props.inbox ?? {
      channel_type: props.conversation.meta?.channel || '',
    }
);
const channelType = computed(() => channelInbox.value.channel_type || '');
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
  isAFacebookInbox,
  isAWebWidgetInbox,
  isALineChannel,
  isAnEmailChannel,
  isATelegramChannel,
  isASmsInbox,
  isATwilioSMSChannel,
  isATwilioWhatsAppChannel,
  isAWhatsAppCloudChannel,
  is360DialogWhatsAppChannel,
  isAWhatsAppChannel,
  isAnInstagramChannel,
  isAnInternalChannel,
  isATiktokChannel,
  isAPIInbox,
} = useInbox(props.conversation.inbox_id);

const inboxHasFeature = feature =>
  INBOX_FEATURE_MAP[feature]?.includes(channelType.value) ?? false;

const inboxSupportsReplyTo = computed(() => ({
  incoming: inboxHasFeature(INBOX_FEATURES.REPLY_TO),
  outgoing:
    inboxHasFeature(INBOX_FEATURES.REPLY_TO_OUTGOING) &&
    !is360DialogWhatsAppChannel.value,
}));

// Contato: mesmo padrão da seção "Contato" do DealModal/DealDrawer
// (imagem 130) — telefone + atributos preenchidos com nome de exibição.
// Os dados já vêm no payload da conversa (meta.sender), sem nova chamada.
const contactAttributeDefinitions = computed(
  () => store.getters['attributes/getContactAttributes'] || []
);

const filledContactAttributes = computed(() => {
  const customAttributes = sender.value?.custom_attributes || {};
  return Object.entries(customAttributes)
    .filter(
      ([, value]) => value !== '' && value !== null && value !== undefined
    )
    .map(([key, value]) => {
      const definition = contactAttributeDefinitions.value.find(
        item => item.attributeKey === key
      );
      return {
        key,
        label: definition?.attributeDisplayName || key,
        value: Array.isArray(value) ? value.join(', ') : value,
      };
    });
});

const hasContactDetails = computed(
  () =>
    !!sender.value?.phone_number || filledContactAttributes.value.length > 0
);

const copiedContactKey = ref(null);

const copyContactValue = async (key, value) => {
  if (!value || !navigator?.clipboard) return;
  try {
    await navigator.clipboard.writeText(String(value));
    copiedContactKey.value = key;
    setTimeout(() => {
      if (copiedContactKey.value === key) copiedContactKey.value = null;
    }, 1500);
  } catch {
    // Sem acesso à área de transferência; o valor continua visível.
  }
};

// Prioridade igual à tela de conversas: ícone de barrinhas
// i-woot-priority-* (as cores já vêm no ícone: amarelo por nível,
// vermelho com exclamação no urgente), mesma ordem do menu da barra
// lateral (Nenhuma, Urgente, Alta, Média, Baixa) e clicar de novo na
// atual limpa para Nenhuma. O controle continua compacto, com setinha.
const priorityOptions = [
  {
    id: null,
    label: t('CONVERSATION.PRIORITY.OPTIONS.NONE'),
    icon: 'i-woot-priority-empty',
    tooltipKey:
      'KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_PRIORITY_TOOLTIP_NONE',
  },
  {
    id: CONVERSATION_PRIORITY.URGENT,
    label: t('CONVERSATION.PRIORITY.OPTIONS.URGENT'),
    icon: 'i-woot-priority-urgent',
    tooltipKey:
      'KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_PRIORITY_TOOLTIP_URGENT',
  },
  {
    id: CONVERSATION_PRIORITY.HIGH,
    label: t('CONVERSATION.PRIORITY.OPTIONS.HIGH'),
    icon: 'i-woot-priority-high',
    tooltipKey:
      'KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_PRIORITY_TOOLTIP_HIGH',
  },
  {
    id: CONVERSATION_PRIORITY.MEDIUM,
    label: t('CONVERSATION.PRIORITY.OPTIONS.MEDIUM'),
    icon: 'i-woot-priority-medium',
    tooltipKey:
      'KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_PRIORITY_TOOLTIP_MEDIUM',
  },
  {
    id: CONVERSATION_PRIORITY.LOW,
    label: t('CONVERSATION.PRIORITY.OPTIONS.LOW'),
    icon: 'i-woot-priority-low',
    tooltipKey:
      'KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_PRIORITY_TOOLTIP_LOW',
  },
];

const currentPriorityOption = computed(
  () =>
    priorityOptions.find(option => option.id === currentPriority.value) ||
    priorityOptions[0]
);
const showPriorityMenu = ref(false);

const setPriority = async option => {
  showPriorityMenu.value = false;
  // Igual à barra lateral: clicar na prioridade atual limpa.
  const priority = option.id === currentPriority.value ? null : option.id;
  try {
    await ConversationApi.togglePriority({
      conversationId: props.conversation.id,
      priority,
    });
    currentPriority.value = priority;
    emit('conversation-updated', {
      id: props.conversation.id,
      priority,
    });
    useAlert(
      t('CONVERSATION.PRIORITY.CHANGE_PRIORITY.SUCCESSFUL', {
        priority: priority
          ? t(`CONVERSATION.PRIORITY.OPTIONS.${priority.toUpperCase()}`)
          : t('CONVERSATION.PRIORITY.OPTIONS.NONE'),
        conversationId: props.conversation.id,
      })
    );
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

// Status em um só controle: mostra o atual, setinha abre Abrir
// conversa / Encerrar / Marcar como pendente.
const statusLabelKey = computed(() => {
  if (currentStatus.value === CONVERSATION_STATUS.RESOLVED) {
    return 'KANBAN.CONVERSATION_KANBAN_RESOLVED';
  }
  if (currentStatus.value === CONVERSATION_STATUS.PENDING) {
    return 'KANBAN.CONVERSATION_KANBAN_PENDING';
  }
  return 'KANBAN.CONVERSATION_KANBAN_OPEN';
});
const showStatusMenu = ref(false);

const closeDialog = () => {
  dialogRef.value?.close?.();
};

const changeStatus = async status => {
  if (isActing.value) return;
  isActing.value = true;
  try {
    await ConversationApi.toggleStatus({
      conversationId: props.conversation.id,
      status,
    });
    currentStatus.value = status;
    emit('conversation-updated', {
      id: props.conversation.id,
      status,
      ...(status === CONVERSATION_STATUS.RESOLVED
        ? { waiting_since: 0 }
        : {}),
    });
    closeDialog();
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    isActing.value = false;
  }
};

// Mensagens com o MESMO componente da tela de conversas (MessageList):
// bolhas, áudio com pausa/retomada/velocidade/transcrição, imagem com
// galeria, vídeo, arquivo, figurinha, template, nota privada, citação,
// horário e ticks — tudo igual, sem imitação.
const galleryAttachments = computed(() =>
  messages.value.flatMap(message => message.attachments || [])
);

const messageListEl = () => messageListRef.value?.$el || null;

const scrollToBottom = async () => {
  await nextTick();
  const el = messageListEl();
  if (el) el.scrollTop = el.scrollHeight;
};

const isNearBottom = () => {
  const el = messageListEl();
  if (!el) return true;
  return el.scrollHeight - el.scrollTop - el.clientHeight < 160;
};

// Últimas 20 mensagens, na ordem da conversa, incluindo atividades
// (igual à tela de conversas).
const loadMessages = async () => {
  isLoadingMessages.value = true;
  try {
    const { data } = await MessageApi.getPreviousMessages({
      conversationId: props.conversation.id,
    });
    messages.value = [...(data?.payload || [])].sort((a, b) => {
      const timeDiff =
        new Date(a.created_at).getTime() - new Date(b.created_at).getTime();
      return timeDiff !== 0 ? timeDiff : a.id - b.id;
    });
    scrollToBottom();
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_LOAD_ERROR'));
  } finally {
    isLoadingMessages.value = false;
  }
};

// Atualiza o card no quadro só com o que mudou nesta conversa.
const emitCardPreview = message => {
  if (!message || message.private || message.message_type === 2) return;
  const now = Math.floor(Date.now() / 1000);
  const changes = {
    id: props.conversation.id,
    unread_count: 0,
    last_activity_at: now,
    timestamp: now,
    messages: [message],
    last_non_activity_message: message,
  };
  if (message.message_type === 0) {
    // Cliente falou: volta a dever resposta.
    changes.waiting_since = message.created_at || now;
  } else {
    changes.waiting_since = 0;
    if (!props.conversation.first_reply_created_at) {
      changes.first_reply_created_at = now;
    }
  }
  emit('conversation-updated', changes);
};

// Ao vivo igual à tela de conversas: mensagem nova/atualizada chega
// pela store (ADD_MESSAGE) e entra na lista sem recarregar. Também
// reflete apagar/editar/reagir pelo menu da mensagem.
const mergeLiveMessage = message => {
  if (!message || message.conversation_id !== props.conversation.id) return;
  const index = messages.value.findIndex(item => item.id === message.id);
  const wasNearBottom = isNearBottom();
  if (index > -1) {
    messages.value[index] = { ...messages.value[index], ...message };
    return;
  }
  // Eco da própria mensagem enviada: troca a pendente pela real.
  const pendingIndex = messages.value.findIndex(
    item => item.echo_id && item.echo_id === message.echo_id
  );
  if (pendingIndex > -1) {
    messages.value[pendingIndex] = message;
    return;
  }
  messages.value = [...messages.value, message];
  if (wasNearBottom || message.message_type !== 0) scrollToBottom();
  if (message.message_type === 0) {
    // Está olhando a conversa: marca lida e a bolinha não volta.
    ConversationApi.markMessageRead({ id: props.conversation.id }).catch(
      () => {}
    );
  }
  emitCardPreview(message);
};

const unsubscribeStore = store.subscribe(mutation => {
  if (mutation.type === 'ADD_MESSAGE') {
    mergeLiveMessage(mutation.payload);
  }
});

// Clicar na citação rola até a mensagem citada, como na conversa.
const onScrollToMessage = ({ messageId } = {}) => {
  const el = messageListEl()?.querySelector(`#message${messageId}`);
  if (!el) return;
  el.scrollIntoView({ behavior: 'smooth', block: 'center' });
  el.classList.add('bg-n-alpha-1');
  setTimeout(() => el.classList.remove('bg-n-alpha-1'), 2000);
};

// "Digitando..." igual à tela de conversas.
const typingUsers = computed(
  () =>
    store.getters['conversationTypingStatus/getUserList'](
      props.conversation.id
    ) || []
);
const typingText = computed(() => {
  if (!typingUsers.value.length) return '';
  const [key, params] = getTypingUsersText(typingUsers.value);
  return t(key, params);
});

// Responder citando (menu da mensagem): mesmo evento e mesmo
// armazenamento da tela de conversas.
const inReplyTo = ref(null);
const shouldShowReplyTo = computed(
  () =>
    !!inReplyTo.value?.id &&
    !isPrivate.value &&
    inboxHasFeature(INBOX_FEATURES.REPLY_TO) &&
    !is360DialogWhatsAppChannel.value
);

const fetchAndSetReplyTo = () => {
  const replyToId = LocalStorage.getFromJsonStore(
    LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO,
    props.conversation.id
  );
  inReplyTo.value =
    messages.value.find(
      message => String(message.id) === String(replyToId)
    ) || null;
};

const onReplyToMessage = message => {
  if (!message) {
    fetchAndSetReplyTo();
    return;
  }
  if (message.conversationId !== props.conversation.id) return;
  inReplyTo.value =
    messages.value.find(item => item.id === message.id) || {
      id: message.id,
      content: message.content,
      message_type: message.messageType,
      content_type: message.contentType,
      content_attributes: message.contentAttributes,
    };
  nextTick(() => replyTextarea.value?.focus());
};

const resetReplyToMessage = () => {
  LocalStorage.deleteFromJsonStore(
    LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO,
    props.conversation.id
  );
  inReplyTo.value = null;
};

// Reenviar mensagem que falhou, igual à tela de conversas: erro
// externo usa a rota de retry; falha local reenvia o mesmo payload.
const pendingPayloads = new Map();

const onRetryMessage = async message => {
  const local = messages.value.find(item => item.id === message.id);
  try {
    if (local?.content_attributes?.external_error || !pendingPayloads.has(message.id)) {
      const { data } = await MessageApi.retry(
        props.conversation.id,
        message.id
      );
      if (data?.id) mergeLiveMessage(data);
      return;
    }
    const payload = pendingPayloads.get(message.id);
    const { data } = await MessageApi.create(payload);
    pendingPayloads.delete(message.id);
    if (data?.id) {
      messages.value = messages.value.map(item =>
        item.id === message.id ? data : item
      );
      emitCardPreview(data);
    }
  } catch (error) {
    useAlert(t('KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_SEND_ERROR'));
  }
};

// Compositor com as mesmas regras do ReplyBox. O ReplyBox inteiro
// depende da conversa selecionada na store (currentChat), que o quadro
// não define; aqui entram as mesmas peças e regras, apontadas para a
// conversa do card.
const canReply = computed(() => props.conversation.can_reply !== false);
const isReplyRestricted = computed(
  () => !canReply.value && !isAWhatsAppChannel.value && !isAPIInbox.value
);
const replyType = ref(
  isReplyRestricted.value
    ? REPLY_EDITOR_MODES.NOTE
    : REPLY_EDITOR_MODES.REPLY
);
const isOnPrivateNote = computed(
  () => replyType.value === REPLY_EDITOR_MODES.NOTE
);
const isPrivate = computed(() =>
  canReply.value || isAWhatsAppChannel.value || isAPIInbox.value
    ? isOnPrivateNote.value
    : true
);
const isEditorDisabled = computed(
  () =>
    (isAWhatsAppChannel.value || isAPIInbox.value) &&
    !isOnPrivateNote.value &&
    !canReply.value
);

const attachedFiles = ref([]);
const showEmojiPicker = ref(false);
const showStickerPicker = ref(false);
const isSending = ref(false);

// Assinatura igual à tela de conversas: preferência por canal nas
// configurações da usuária, texto da assinatura do perfil.
const messageSignature = computed(
  () => store.getters.getMessageSignature || ''
);
const signaturePreferenceChannel = computed(() =>
  isAUnoapiChannel.value ? `${channelType.value} Unoapi` : channelType.value
);
const sendWithSignature = computed(() => {
  if (isAUnoapiChannel.value) return false;
  return fetchSignatureFlagFromUISettings(
    signaturePreferenceChannel.value,
    false
  );
});
const showSignatureButton = computed(
  () =>
    !isPrivate.value &&
    !isEditorDisabled.value &&
    !isAUnoapiChannel.value &&
    !!messageSignature.value
);

const toggleSignatureForDraft = message => {
  if (isEditorDisabled.value && sendWithSignature.value) return message;
  const effectiveChannelType = getEffectiveChannelType(
    channelType.value,
    props.inbox?.medium || ''
  );
  return sendWithSignature.value
    ? appendSignature(message, messageSignature.value, effectiveChannelType)
    : removeSignature(message, messageSignature.value, effectiveChannelType);
};

const toggleMessageSignature = () => {
  setSignatureFlagForInbox(
    signaturePreferenceChannel.value,
    !sendWithSignature.value
  );
  nextTick(() => {
    replyText.value = toggleSignatureForDraft(replyText.value);
  });
};

// Rascunho compartilhado com a tela de conversas: mesma chave
// draft-<conversa>-<modo>, salvo sozinho ao digitar.
const draftKey = (mode = replyType.value) =>
  `draft-${props.conversation.id}-${mode}`;

const maxLength = computed(() => {
  if (isPrivate.value) return MESSAGE_MAX_LENGTH.GENERAL;
  if (isAFacebookInbox.value) return MESSAGE_MAX_LENGTH.FACEBOOK;
  if (isATelegramChannel.value) return MESSAGE_MAX_LENGTH.TELEGRAM;
  if (isATiktokChannel.value) return MESSAGE_MAX_LENGTH.TIKTOK;
  if (isATwilioWhatsAppChannel.value)
    return MESSAGE_MAX_LENGTH.TWILIO_WHATSAPP;
  if (isAWhatsAppCloudChannel.value)
    return MESSAGE_MAX_LENGTH.WHATSAPP_CLOUD;
  if (isASmsInbox.value) return MESSAGE_MAX_LENGTH.TWILIO_SMS;
  if (isAnEmailChannel.value) return MESSAGE_MAX_LENGTH.EMAIL;
  if (isATwilioSMSChannel.value) return MESSAGE_MAX_LENGTH.TWILIO_SMS;
  if (isAWhatsAppChannel.value) return MESSAGE_MAX_LENGTH.WHATSAPP_CLOUD;
  return MESSAGE_MAX_LENGTH.GENERAL;
});
const charactersRemaining = computed(
  () => maxLength.value - replyText.value.length
);
const isMessageLengthReachingThreshold = computed(
  () => replyText.value.length > maxLength.value - 50
);

const saveDraft = (mode = replyType.value) => {
  store.dispatch('draftMessages/set', {
    key: draftKey(mode),
    message: trimContent(replyText.value || '', maxLength.value),
  });
};
const autoSaveDraft = debounce(() => saveDraft(), 500, true);

const loadDraft = () => {
  const messageFromStore =
    store.getters['draftMessages/get'](draftKey()) || '';
  replyText.value = toggleSignatureForDraft(messageFromStore);
};

watch(replyText, () => autoSaveDraft());

// Anexo: mesmas caixas e mesmos tipos/limites do ReplyBox.
const showFileUpload = computed(() => {
  const imageSend =
    props.conversation.additional_attributes?.tiktok_capabilities
      ?.image_send;
  const tiktokAttachmentSupported = imageSend ?? true;
  return (
    isAWebWidgetInbox.value ||
    isAFacebookInbox.value ||
    isAWhatsAppChannel.value ||
    isAPIInbox.value ||
    isAnEmailChannel.value ||
    isASmsInbox.value ||
    isATelegramChannel.value ||
    isALineChannel.value ||
    isANotificaMeChannel.value ||
    isAnInstagramChannel.value ||
    isAnInternalChannel.value ||
    (isATiktokChannel.value && tiktokAttachmentSupported)
  );
});
const showAttachButton = computed(
  () => showFileUpload.value || isPrivate.value
);
const allowedFileTypes = computed(() => {
  if (isPrivate.value) return getAllowedFileTypesByChannel();
  return getAllowedFileTypesByChannel({
    channelType: channelType.value,
    medium: props.inbox?.medium,
  });
});

const attachFile = ({ blob, file }) => {
  if (!showFileUpload.value && !isOnPrivateNote.value) return false;
  const previewObjectUrl = URL.createObjectURL(file.file);
  attachedFiles.value.push({
    currentChatId: props.conversation.id,
    resource: blob || file,
    isPrivate: isPrivate.value,
    thumb: previewObjectUrl,
    previewObjectUrl,
    blobSignedId: blob ? blob.signed_id : undefined,
    isRecordedAudio: file?.isRecordedAudio || false,
    isVoiceMessage: file?.isRecordedAudio || false,
  });
  return true;
};

const { onFileUpload } = useFileUpload({
  attachFile,
  inbox: computed(() => props.inbox),
  isPrivateNote: isPrivate,
  conversationId: props.conversation.id,
  isUnoapiChannel: isAUnoapiChannel,
});

const onFilesSelected = event => {
  [...(event.target.files || [])].forEach(file => {
    onFileUpload({ name: file.name, type: file.type, size: file.size, file });
  });
  event.target.value = '';
};

const revokeAttachmentPreviews = (attachments = attachedFiles.value) => {
  attachments.forEach(attachment => {
    if (attachment?.previewObjectUrl) {
      URL.revokeObjectURL(attachment.previewObjectUrl);
    }
  });
};

const clearAttachedFiles = () => {
  revokeAttachmentPreviews();
  attachedFiles.value = [];
};

const removeAttachment = attachments => {
  const retained = new Set(attachments);
  revokeAttachmentPreviews(
    attachedFiles.value.filter(attachment => !retained.has(attachment))
  );
  attachedFiles.value = attachments;
  if (!attachments.some(attachment => attachment.isRecordedAudio)) {
    hasRecordedAudio.value = false;
  }
};

// Áudio: mesmo fluxo da tela de conversas — gravar, pausar a
// gravação, continuar, ouvir a prévia antes de enviar, descartar ou
// gravar de novo. O botão central pausa/continua/toca conforme o
// estado, igual ao compositor compacto.
const isRecordingAudio = ref(false);
const recordingAudioState = ref('');
const recordingAudioDurationText = ref('00:00');
const hasRecordedAudio = ref(false);
const isRecordedAudioUploadPending = ref(false);
const sendRecordedAudioAfterUpload = ref(false);

const showAudioRecorder = computed(
  () => !isOnPrivateNote.value && showFileUpload.value
);
const showStickerButton = computed(
  () =>
    (isAWhatsAppCloudChannel.value || isAUnoapiChannel.value) &&
    !isPrivate.value
);

// Formato igual ao ReplyBox: nuvem do WhatsApp OGG,
// WhatsApp/Telegram/NotificaMe/API MP3, o resto WAV.
const audioRecordFormat = computed(() => {
  if (isAWhatsAppCloudChannel.value) return AUDIO_FORMATS.OGG;
  if (
    isAWhatsAppChannel.value ||
    isATelegramChannel.value ||
    isANotificaMeChannel.value
  ) {
    return AUDIO_FORMATS.MP3;
  }
  if (isAPIInbox.value) return AUDIO_FORMATS.MP3;
  return AUDIO_FORMATS.WAV;
});

const resetAudioRecorderInput = () => {
  recordingAudioDurationText.value = '00:00';
  isRecordingAudio.value = false;
  recordingAudioState.value = '';
  hasRecordedAudio.value = false;
  isRecordedAudioUploadPending.value = false;
  sendRecordedAudioAfterUpload.value = false;
  const recorded = attachedFiles.value.filter(file => file?.isRecordedAudio);
  revokeAttachmentPreviews(recorded);
  attachedFiles.value = attachedFiles.value.filter(
    file => !file?.isRecordedAudio
  );
};

const toggleAudioRecorder = () => {
  isRecordingAudio.value = !isRecordingAudio.value;
  if (!isRecordingAudio.value) resetAudioRecorderInput();
};

const cancelAudioRecorder = () => {
  isRecordingAudio.value = false;
  resetAudioRecorderInput();
};

const restartAudioRecorder = () => {
  cancelAudioRecorder();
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
    onSendReply();
  }
};

const onAudioRecorderError = () => {
  resetAudioRecorderInput();
  useAlert(t('CONVERSATION.REPLYBOX.TIP_AUDIORECORDER_ERROR'));
};

// Trocar entre responder e nota privada: limpa anexos/gravação e
// troca o rascunho, igual ao ReplyBox.
const setReplyMode = mode => {
  if (mode === replyType.value) return;
  if (attachedFiles.value.length > 0) clearAttachedFiles();
  saveDraft(replyType.value);
  store.dispatch('draftMessages/setReplyEditorMode', { mode });
  if (canReply.value || isAWhatsAppChannel.value || isAPIInbox.value) {
    replyType.value = mode;
  }
  if (isRecordingAudio.value) toggleAudioRecorder();
  loadDraft();
};

const togglePrivateNote = () => {
  setReplyMode(
    isOnPrivateNote.value ? REPLY_EDITOR_MODES.REPLY : REPLY_EDITOR_MODES.NOTE
  );
};

const onEmojiSelect = ({ value }) => {
  const emoji = value || '';
  const textarea = replyTextarea.value;
  if (!textarea) {
    replyText.value += emoji;
    return;
  }
  const start = textarea.selectionStart ?? replyText.value.length;
  const end = textarea.selectionEnd ?? replyText.value.length;
  replyText.value =
    replyText.value.slice(0, start) + emoji + replyText.value.slice(end);
  nextTick(() => {
    textarea.focus();
    textarea.selectionStart = textarea.selectionEnd = start + emoji.length;
  });
};

// "Digitando" para o contato, igual ao ReplyBox.
let typingOn = false;
let typingOffTimer = null;
const toggleTyping = status => {
  store.dispatch('conversationTypingStatus/toggleTyping', {
    status,
    conversationId: props.conversation.id,
    isPrivate: isPrivate.value,
  });
};
const onComposerInput = () => {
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

// Variáveis {{contact.name}} etc.: na tela de conversas o editor troca
// pela valor ao fechar as chaves; aqui a troca acontece ao enviar, com
// o mesmo aviso de variável sem valor.
const messageVariables = computed(() => ({
  ...getMessageVariables({
    conversation: props.conversation,
    contact: sender.value,
    inbox: props.inbox,
  }),
  ...getContactVariables(sender.value),
  ...getAgentVariables(currentUser.value),
}));

const hasComposerContent = computed(
  () => !!replyText.value.trim() || attachedFiles.value.length > 0
);

const isSendDisabled = computed(() => {
  if (isEditorDisabled.value) return true;
  if (isRecordingAudio.value) return false;
  if (attachedFiles.value.length > 0 || hasRecordedAudio.value) return false;
  return !replyText.value.trim() || replyText.value.length > maxLength.value;
});

const sendButtonLabel = computed(() => {
  const text = isPrivate.value
    ? t('CONVERSATION.REPLYBOX.CREATE')
    : t('CONVERSATION.REPLYBOX.SEND');
  const keyLabel = isEditorHotKeyEnabled('cmd_enter') ? '(⌘↵)' : '(↵)';
  return `${text} ${keyLabel}`;
});

const setReplyToInPayload = payload => {
  if (!inReplyTo.value?.id) return payload;
  return {
    ...payload,
    contentAttributes: {
      ...(payload.contentAttributes || {}),
      in_reply_to: inReplyTo.value.id,
    },
  };
};

const attachmentFileValue = attachment =>
  globalConfig.value.directUploadsEnabled
    ? attachment.blobSignedId
    : attachment.resource.file;

// WhatsApp/Instagram/TikTok: cada anexo é uma mensagem, legenda só
// no primeiro (Instagram/TikTok sem legenda, texto separado) —
// exatamente como o ReplyBox monta.
const buildPayloads = message => {
  const isOnWhatsApp =
    isATwilioWhatsAppChannel.value ||
    isAWhatsAppCloudChannel.value ||
    isAUnoapiChannel.value ||
    is360DialogWhatsAppChannel.value;
  const splitAttachments =
    (isOnWhatsApp || isAnInstagramChannel.value || isATiktokChannel.value) &&
    !isPrivate.value;

  if (!splitAttachments) {
    let payload = {
      conversationId: props.conversation.id,
      message,
      private: isPrivate.value,
    };
    payload = setReplyToInPayload(payload);
    if (attachedFiles.value.length) {
      payload.files = attachedFiles.value.map(attachmentFileValue);
      payload.isVoiceMessage = attachedFiles.value.some(
        attachment => attachment.isRecordedAudio
      );
    }
    return [payload];
  }

  const payloads = [];
  if (attachedFiles.value.length) {
    let caption =
      isAnInstagramChannel.value || isATiktokChannel.value ? '' : message;
    attachedFiles.value.forEach(attachment => {
      let payload = {
        conversationId: props.conversation.id,
        files: [attachmentFileValue(attachment)],
        private: false,
        message: caption,
        isVoiceMessage: !!attachment.isRecordedAudio,
      };
      payload = setReplyToInPayload(payload);
      payloads.push(payload);
      if (!isAnInstagramChannel.value) caption = '';
    });
  }
  const hasNoAttachments = !attachedFiles.value.length;
  if (
    ((isAnInstagramChannel.value || isATiktokChannel.value) && message) ||
    (!isAnInstagramChannel.value &&
      !isATiktokChannel.value &&
      hasNoAttachments &&
      message)
  ) {
    payloads.push(
      setReplyToInPayload({
        conversationId: props.conversation.id,
        message,
        private: false,
      })
    );
  }
  return payloads;
};

const clearComposerAfterSend = () => {
  replyText.value = '';
  if (sendWithSignature.value && !isPrivate.value) {
    replyText.value = appendSignature(
      '',
      messageSignature.value,
      getEffectiveChannelType(channelType.value, props.inbox?.medium || '')
    );
  }
  clearAttachedFiles();
  resetReplyToMessage();
  resetAudioRecorderInput();
  showEmojiPicker.value = false;
};

const sendPayloads = async payloads => {
  for (const payload of payloads) {
    const pending = createPendingMessage({
      ...payload,
      inbox_id: props.conversation.inbox_id,
      sender: {
        name: currentUser.value.name,
        thumbnail: currentUser.value.avatar_url,
      },
    });
    pendingPayloads.set(pending.id, {
      ...payload,
      echo_id: pending.echo_id,
    });
    messages.value = [...messages.value, pending];
    scrollToBottom();
    try {
      const { data } = await MessageApi.create({
        ...payload,
        echo_id: pending.echo_id,
      });
      pendingPayloads.delete(pending.id);
      if (data?.id) {
        messages.value = messages.value.map(item =>
          item.id === pending.id ? data : item
        );
        emitCardPreview(data);
      }
    } catch (error) {
      messages.value = messages.value.map(item =>
        item.id === pending.id ? { ...item, status: 'failed' } : item
      );
      useAlert(t('KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_SEND_ERROR'));
    }
  }
};

const undefinedVariables = ref([]);
const undefinedVariablesDialogRef = ref(null);

const confirmSend = async () => {
  if (isSendDisabled.value || isSending.value) return;
  isSending.value = true;
  try {
    let message = replyText.value;
    if (!isPrivate.value) {
      message = replaceVariablesInMessage({
        message,
        variables: messageVariables.value,
      });
    }
    const payloads = buildPayloads(message);
    clearComposerAfterSend();
    stopTyping();
    await sendPayloads(payloads);
  } finally {
    isSending.value = false;
  }
};

const onSendReply = () => {
  if (
    isRecordingAudio.value &&
    (!recordingAudioState.value ||
      recordingAudioState.value === 'recording-paused')
  ) {
    // Enviar com a gravação pausada finaliza e envia ao terminar.
    sendRecordedAudioAfterUpload.value = true;
    audioRecorderRef.value?.stopRecording();
    return;
  }
  if (hasRecordedAudio.value && isRecordedAudioUploadPending.value) {
    sendRecordedAudioAfterUpload.value = true;
    return;
  }
  const undefinedVars = getUndefinedVariablesInMessage({
    message: replyText.value,
    variables: messageVariables.value,
  });
  if (undefinedVars.length > 0) {
    undefinedVariables.value = undefinedVars;
    nextTick(() => undefinedVariablesDialogRef.value?.open?.());
    return;
  }
  confirmSend();
};

const onComposerKeydown = event => {
  if (event.key !== 'Enter') return;
  const cmdEnter = isEditorHotKeyEnabled('cmd_enter');
  if (cmdEnter) {
    if (event.metaKey || event.ctrlKey) {
      event.preventDefault();
      onSendReply();
    }
    return;
  }
  if (!event.shiftKey) {
    event.preventDefault();
    onSendReply();
  }
};

const sendSticker = async sticker => {
  showStickerPicker.value = false;
  await sendPayloads([
    {
      conversationId: props.conversation.id,
      message: '',
      contentType: 'sticker',
      contentAttributes: {
        sticker_id: sticker.id,
        sticker_url: sticker.file_url,
      },
      private: false,
    },
  ]);
};

onMounted(() => {
  // Espera o diálogo entrar no documento (teleporte) antes de abrir,
  // senão o showModal pode falhar e a janela nunca aparece.
  nextTick(() => dialogRef.value?.open?.());
  loadDraft();
  // Lida ao abrir: a bolinha some do card na hora, sem recarregar.
  ConversationApi.markMessageRead({ id: props.conversation.id })
    .then(() => {
      emit('conversation-updated', {
        id: props.conversation.id,
        unread_count: 0,
      });
    })
    .catch(() => {});
  if (contactAttributeDefinitions.value.length === 0) {
    store.dispatch('attributes/get');
  }
  loadMessages().then(fetchAndSetReplyTo);
  emitter.on(BUS_EVENTS.TOGGLE_REPLY_TO_MESSAGE, onReplyToMessage);
  emitter.on(BUS_EVENTS.SCROLL_TO_MESSAGE, onScrollToMessage);
});

onUnmounted(() => {
  saveDraft();
  stopTyping();
  unsubscribeStore();
  emitter.off(BUS_EVENTS.TOGGLE_REPLY_TO_MESSAGE, onReplyToMessage);
  emitter.off(BUS_EVENTS.SCROLL_TO_MESSAGE, onScrollToMessage);
  revokeAttachmentPreviews();
});
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="edit"
    width="2xl"
    mobile-constrained
    :overflow-y-auto="true"
    :show-cancel-button="false"
    :show-confirm-button="false"
    @close="$emit('close')"
  >
    <div class="flex max-h-[70dvh] flex-col gap-3 max-sm:max-h-full max-sm:min-h-0 max-sm:flex-1">
      <div class="flex items-center gap-2.5">
        <!-- Sem foto não mostra nada: sem círculo e sem iniciais, como no
          card do negócio e no card da conversa. -->
        <Avatar
          v-if="sender.thumbnail"
          :name="contactName"
          :src="sender.thumbnail"
          :size="40"
          rounded-full
        />
        <div class="min-w-0 flex-1">
          <h3
            class="truncate text-base font-semibold text-slate-900 dark:text-white"
          >
            {{ contactName }}
          </h3>
          <div
            v-if="inboxLabel"
            class="mt-0.5 flex items-center gap-1 text-xs text-slate-500 dark:text-slate-400"
          >
            <ChannelIcon
              :inbox="channelInbox"
              use-brand-icon
              class="size-3.5 shrink-0 text-slate-500 dark:text-slate-400"
            />
            <span class="truncate">
              {{
                t('KANBAN.CONVERSATION_KANBAN_FROM', { channel: inboxLabel })
              }}
            </span>
          </div>
        </div>
        <button
          type="button"
          :title="t('KANBAN.CLOSE')"
          class="shrink-0 rounded-lg p-1.5 text-slate-500 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-700"
          @click="closeDialog"
        >
          <span class="i-lucide-x size-5" />
        </button>
      </div>

      <!-- Contato: telefone + atributos preenchidos, com cópia. Some
        quando não há nada preenchido. -->
      <div
        v-if="hasContactDetails"
        class="flex flex-col gap-1.5 border-t border-slate-200 pt-3 dark:border-slate-700"
      >
        <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.CONTACT') }}
        </h3>
        <dl class="flex flex-col gap-1.5">
          <div
            v-if="sender.phone_number"
            class="flex items-baseline gap-2 text-sm"
          >
            <dt class="w-24 shrink-0 text-xs text-slate-500 dark:text-slate-400">
              {{ t('KANBAN.CONTACT_PHONE') }}
            </dt>
            <dd class="min-w-0 break-words text-slate-800 dark:text-slate-100">
              {{ sender.phone_number }}
            </dd>
            <button
              type="button"
              class="shrink-0 text-slate-400 hover:text-slate-600 dark:text-slate-500 dark:hover:text-slate-300"
              :title="
                copiedContactKey === 'phone'
                  ? t('KANBAN.COPIED')
                  : t('KANBAN.COPY_VALUE')
              "
              @click="copyContactValue('phone', sender.phone_number)"
            >
              <span
                :class="
                  copiedContactKey === 'phone'
                    ? 'i-lucide-check'
                    : 'i-lucide-copy'
                "
              />
            </button>
          </div>
          <div
            v-for="attribute in filledContactAttributes"
            :key="attribute.key"
            class="flex items-baseline gap-2 text-sm"
          >
            <dt
              class="w-24 shrink-0 truncate text-xs text-slate-500 dark:text-slate-400"
              :title="attribute.label"
            >
              {{ attribute.label }}
            </dt>
            <dd class="min-w-0 break-words text-slate-800 dark:text-slate-100">
              {{ attribute.value }}
            </dd>
            <button
              type="button"
              class="shrink-0 text-slate-400 hover:text-slate-600 dark:text-slate-500 dark:hover:text-slate-300"
              :title="
                copiedContactKey === attribute.key
                  ? t('KANBAN.COPIED')
                  : t('KANBAN.COPY_VALUE')
              "
              @click="copyContactValue(attribute.key, attribute.value)"
            >
              <span
                :class="
                  copiedContactKey === attribute.key
                    ? 'i-lucide-check'
                    : 'i-lucide-copy'
                "
              />
            </button>
          </div>
        </dl>
      </div>

      <!-- Prioridade: mesmo ícone de barrinhas e cores da tela de
        conversas, controle compacto com setinha. -->
      <div
        class="relative"
        v-on-click-outside="() => (showPriorityMenu = false)"
        @keydown.esc="showPriorityMenu = false"
      >
        <button
          type="button"
          :title="t(currentPriorityOption.tooltipKey)"
          class="flex items-center gap-0.5 rounded-lg p-1.5 hover:bg-slate-100 dark:hover:bg-slate-700"
          @click="showPriorityMenu = !showPriorityMenu"
        >
          <span
            class="size-4 text-n-slate-5"
            :class="currentPriorityOption.icon"
          />
          <span
            class="i-lucide-chevron-down size-3.5 shrink-0 text-slate-400 transition-transform"
            :class="showPriorityMenu ? 'rotate-180' : ''"
          />
        </button>
        <ul
          v-if="showPriorityMenu"
          class="absolute left-0 z-20 mt-1 w-48 max-w-[calc(100vw-4rem)] rounded-lg border border-slate-200 bg-white py-1 shadow-lg dark:border-slate-700 dark:bg-slate-800"
        >
          <li v-for="option in priorityOptions" :key="option.label">
            <button
              type="button"
              class="flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
              @click="setPriority(option)"
            >
              <span class="flex items-center gap-2">
                <span class="size-4 text-n-slate-5" :class="option.icon" />
                {{ option.label }}
              </span>
              <span
                v-if="currentPriority === option.id"
                class="i-lucide-check size-4 shrink-0 text-violet-500"
              />
            </button>
          </li>
        </ul>
      </div>

      <!-- Lista de mensagens: o mesmo MessageList da tela de conversas,
        com o mesmo fundo configurado (CONVERSATION_STYLE_CSS). -->
      <div class="relative flex min-h-0 flex-1 flex-col">
        <div
          v-if="isLoadingMessages"
          class="flex flex-1 items-center justify-center rounded-lg py-10"
        >
          <Spinner />
        </div>
        <p
          v-else-if="messages.length === 0"
          class="py-6 text-center text-sm text-slate-400 dark:text-slate-500"
        >
          {{ t('KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_NO_MESSAGES') }}
        </p>
        <MessageList
          v-else
          ref="messageListRef"
          class="conversation-panel min-h-0 flex-1 overflow-y-auto rounded-lg pb-4"
          :style="globalConfig.conversationStyleCss"
          :messages="messages"
          :current-user-id="currentUser.id"
          :is-an-email-channel="isAnEmailChannel"
          :inbox-supports-reply-to="inboxSupportsReplyTo"
          :conversation-id="props.conversation.id"
          :is-group-conversation="!!props.conversation.group"
          :gallery-attachments="galleryAttachments"
          :enable-forward="false"
          @retry="onRetryMessage"
        />
        <div
          v-if="typingText"
          class="flex items-center gap-2 px-2 pt-1 text-xs text-slate-500 dark:text-slate-400"
        >
          <span class="i-lucide-loader-circle size-3.5 animate-spin" />
          {{ typingText }}
        </div>
      </div>

      <!-- Compositor: mesmas regras do ReplyBox (emoji, anexo, áudio
        com pausa/prévia, figurinha, nota privada, assinatura,
        rascunho, limite de caracteres). -->
      <div class="flex flex-col gap-2">
        <ReplyToMessage
          v-if="shouldShowReplyTo"
          :message="inReplyTo"
          @dismiss="resetReplyToMessage"
        />
        <AttachmentsPreview
          v-if="attachedFiles.length && !isRecordingAudio"
          :attachments="attachedFiles"
          @remove-attachment="removeAttachment"
        />

        <!-- Gravando: lixeira e tempo juntos de um lado, onda,
          pausar/continuar/ouvir agrupados e a setinha de enviar
          sempre colorida no canto. -->
        <div
          v-if="isRecordingAudio"
          class="relative flex items-center gap-2 rounded-lg border border-slate-300 bg-white px-2 py-1.5 dark:border-slate-600 dark:bg-slate-800"
        >
          <button
            type="button"
            :title="t('CONVERSATION.REPLYBOX.COMPACT.DISCARD_AUDIO')"
            class="shrink-0 rounded-lg p-1.5 text-red-500 hover:bg-red-50 dark:hover:bg-red-900/30"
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
            class="shrink-0 rounded-lg p-1.5 text-red-500 hover:bg-red-50 dark:hover:bg-red-900/30"
            @click="restartAudioRecorder"
          >
            <span class="i-ph-microphone size-5" />
          </button>
          <button
            type="button"
            :title="sendButtonLabel"
            :disabled="sendRecordedAudioAfterUpload"
            class="flex size-9 shrink-0 items-center justify-center rounded-full bg-woot-500 text-white hover:bg-woot-600 disabled:opacity-50"
            @click="onSendReply"
          >
            <span class="i-lucide-send size-4" />
          </button>
        </div>

        <template v-else>
          <textarea
            ref="replyTextarea"
            v-model="replyText"
            rows="2"
            :disabled="isEditorDisabled"
            :placeholder="
              isPrivate
                ? t('CONVERSATION.REPLYBOX.COMPACT.PRIVATE_PLACEHOLDER')
                : t('CONVERSATION.REPLYBOX.COMPACT.PLACEHOLDER')
            "
            class="min-w-0 resize-none rounded-lg border px-3 py-2 text-sm disabled:opacity-50"
            :class="
              isPrivate
                ? 'border-amber-300 bg-amber-50 dark:border-amber-700 dark:bg-amber-900/20 dark:text-slate-100'
                : 'border-slate-300 bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100'
            "
            @input="onComposerInput"
            @blur="saveDraft()"
            @keydown="onComposerKeydown"
          />
          <div class="flex flex-wrap items-center gap-1">
            <div
              class="relative"
              v-on-click-outside="() => (showEmojiPicker = false)"
            >
              <button
                type="button"
                :title="t('CONVERSATION.REPLYBOX.TIP_EMOJI_ICON')"
                :disabled="isEditorDisabled"
                class="rounded-lg p-1.5 text-slate-500 hover:bg-slate-100 disabled:opacity-50 dark:text-slate-300 dark:hover:bg-slate-700"
                @click="showEmojiPicker = !showEmojiPicker"
              >
                <span class="i-lucide-smile size-5" />
              </button>
              <EmojiIconPicker
                v-if="showEmojiPicker"
                mode="emoji"
                class="absolute bottom-full left-0 z-20 mb-2"
                @select="onEmojiSelect"
              />
            </div>
            <button
              v-if="showAttachButton"
              type="button"
              :title="t('CONVERSATION.REPLYBOX.TIP_ATTACH_ICON')"
              :disabled="isEditorDisabled"
              class="rounded-lg p-1.5 text-slate-500 hover:bg-slate-100 disabled:opacity-50 dark:text-slate-300 dark:hover:bg-slate-700"
              @click="fileInput?.click()"
            >
              <span class="i-lucide-paperclip size-5" />
            </button>
            <button
              v-if="showAudioRecorder"
              type="button"
              :title="t('CONVERSATION.REPLYBOX.TIP_AUDIORECORDER_ICON')"
              :disabled="isEditorDisabled"
              class="rounded-lg p-1.5 text-slate-500 hover:bg-slate-100 disabled:opacity-50 dark:text-slate-300 dark:hover:bg-slate-700"
              @click="toggleAudioRecorder"
            >
              <span class="i-lucide-mic size-5" />
            </button>
            <button
              v-if="showStickerButton"
              type="button"
              :title="t('CONVERSATION.REPLYBOX.TIP_STICKER_ICON')"
              :disabled="isEditorDisabled"
              class="rounded-lg p-1.5 text-slate-500 hover:bg-slate-100 disabled:opacity-50 dark:text-slate-300 dark:hover:bg-slate-700"
              @click="showStickerPicker = true"
            >
              <span class="i-lucide-sticker size-5" />
            </button>
            <button
              v-if="showSignatureButton"
              type="button"
              :title="
                sendWithSignature
                  ? t('CONVERSATION.FOOTER.DISABLE_SIGN_TOOLTIP')
                  : t('CONVERSATION.FOOTER.ENABLE_SIGN_TOOLTIP')
              "
              class="rounded-lg p-1.5 hover:bg-slate-100 dark:hover:bg-slate-700"
              :class="
                sendWithSignature
                  ? 'bg-violet-100 text-violet-700 dark:bg-violet-900/40 dark:text-violet-300'
                  : 'text-slate-500 dark:text-slate-300'
              "
              @click="toggleMessageSignature"
            >
              <span class="i-ph-signature size-5" />
            </button>
            <button
              type="button"
              :title="t('CONVERSATION.REPLYBOX.PRIVATE_NOTE')"
              class="rounded-lg p-1.5 hover:bg-slate-100 dark:hover:bg-slate-700"
              :class="
                isPrivate
                  ? 'bg-amber-100 text-amber-700 dark:bg-amber-900/40 dark:text-amber-300'
                  : 'text-slate-500 dark:text-slate-300'
              "
              @click="togglePrivateNote"
            >
              <span class="i-lucide-lock size-5" />
            </button>
            <span
              v-if="isMessageLengthReachingThreshold"
              class="text-xs"
              :class="
                charactersRemaining < 0
                  ? 'text-red-500'
                  : 'text-slate-400 dark:text-slate-500'
              "
            >
              {{ charactersRemaining }}
            </span>
            <div class="flex-1" />
            <button
              type="button"
              :disabled="isSendDisabled || isSending || !hasComposerContent"
              class="flex shrink-0 items-center gap-1.5 rounded-lg px-3 py-2 text-sm font-medium text-white disabled:opacity-50"
              :class="
                isPrivate
                  ? 'bg-amber-600 hover:bg-amber-700'
                  : 'bg-woot-500 hover:bg-woot-600'
              "
              @click="onSendReply"
            >
              <span class="i-lucide-send-horizontal size-4" />
              {{ sendButtonLabel }}
            </button>
          </div>
          <input
            ref="fileInput"
            type="file"
            multiple
            :accept="allowedFileTypes"
            class="hidden"
            @change="onFilesSelected"
          />
        </template>
      </div>

      <!-- Status em um só controle: mostra o status atual; a setinha
        abre Abrir conversa, Encerrar e Marcar como pendente. -->
      <div
        class="flex flex-wrap gap-2 border-t border-slate-200 pt-3 dark:border-slate-700"
      >
        <div
          class="relative"
          v-on-click-outside="() => (showStatusMenu = false)"
          @keydown.esc="showStatusMenu = false"
        >
          <button
            type="button"
            class="flex items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700"
            @click="showStatusMenu = !showStatusMenu"
          >
            {{ t(statusLabelKey) }}
            <span
              class="i-lucide-chevron-down size-4 shrink-0 transition-transform"
              :class="showStatusMenu ? 'rotate-180' : ''"
            />
          </button>
          <ul
            v-if="showStatusMenu"
            class="absolute bottom-full left-0 z-20 mb-1 w-56 max-w-[calc(100vw-4rem)] rounded-lg border border-slate-200 bg-white py-1 shadow-lg dark:border-slate-700 dark:bg-slate-800"
          >
            <li>
              <button
                type="button"
                class="flex w-full items-center gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-700"
                @click="$emit('open-full', conversation)"
              >
                <span class="i-lucide-arrow-up-right size-4 shrink-0" />
                {{ t('KANBAN.OPEN_CONVERSATION') }}
              </button>
            </li>
            <li>
              <button
                type="button"
                :disabled="isActing"
                class="flex w-full items-center gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-700"
                @click="changeStatus(CONVERSATION_STATUS.RESOLVED)"
              >
                <span class="i-lucide-check size-4 shrink-0 text-emerald-600" />
                {{ t('KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_RESOLVE') }}
              </button>
            </li>
            <li>
              <button
                type="button"
                :disabled="isActing"
                class="flex w-full items-center gap-2 px-3 py-2 text-left text-sm text-slate-700 hover:bg-slate-100 disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-700"
                @click="changeStatus(CONVERSATION_STATUS.PENDING)"
              >
                <span class="i-lucide-clock size-4 shrink-0 text-amber-600" />
                {{ t('KANBAN.CONVERSATION_KANBAN_QUICK_VIEW_MARK_PENDING') }}
              </button>
            </li>
          </ul>
        </div>
      </div>
    </div>
    <StickerPickerDialog
      :show="showStickerPicker"
      :inbox-id="Number(props.conversation.inbox_id || props.inbox?.id)"
      @close="showStickerPicker = false"
      @send="sendSticker"
    />
    <Dialog
      ref="undefinedVariablesDialogRef"
      :title="t('CONVERSATION.REPLYBOX.UNDEFINED_VARIABLES.TITLE')"
      :confirm-button-label="
        t('CONVERSATION.REPLYBOX.UNDEFINED_VARIABLES.CONFIRM.YES')
      "
      @confirm="
        undefinedVariablesDialogRef?.close?.();
        confirmSend();
      "
    >
      <p class="text-sm text-slate-600 dark:text-slate-300">
        {{
          t('CONVERSATION.REPLYBOX.UNDEFINED_VARIABLES.MESSAGE', {
            undefinedVariablesCount: undefinedVariables.length,
            undefinedVariables: undefinedVariables.join(', '),
          })
        }}
      </p>
    </Dialog>
  </Dialog>
</template>
