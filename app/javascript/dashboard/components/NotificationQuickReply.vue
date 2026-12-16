<script setup>
import { nextTick, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import MessageApi from 'dashboard/api/inbox/message';
import { useAlert } from 'dashboard/composables';

// Caixinha flutuante de resposta rápida: clicar em "Responder" na
// janelinha de notificação abre isto por cima da tela atual, sem sair de
// onde a pessoa está. O service worker manda os dados por postMessage;
// sem aba aberta, ele abre o app com ?quick_reply= e a caixinha aparece
// por cima da tela que abrir.
const { t } = useI18n();

const visible = ref(false);
const accountId = ref(null);
const conversationId = ref(null);
const title = ref('');
const preview = ref('');
const message = ref('');
const sending = ref(false);
const error = ref('');
const textarea = ref(null);

const open = payload => {
  if (!payload?.conversationId) return;
  // A conta vem da notificação: usar a conta da rota aberta mandava a
  // resposta para a conta errada (ou 404 sem conta na rota) e a
  // mensagem sumia sem chegar ao cliente.
  accountId.value = payload.accountId || null;
  conversationId.value = payload.conversationId;
  title.value = payload.title || '';
  preview.value = payload.body || '';
  message.value = payload.draft || '';
  error.value = '';
  visible.value = true;
  nextTick(() => textarea.value?.focus());
};

const close = () => {
  if (sending.value) return;
  visible.value = false;
  message.value = '';
  error.value = '';
};

const send = async () => {
  const content = message.value.trim();
  if (!content || sending.value) return;
  sending.value = true;
  error.value = '';
  try {
    const { data } = await MessageApi.create({
      accountId: accountId.value,
      conversationId: conversationId.value,
      message: content,
      private: false,
    });
    if (data?.status === 'failed') {
      throw new Error(data.external_error || 'send_failed');
    }
    sending.value = false;
    visible.value = false;
    message.value = '';
    useAlert(t('CONVERSATION.NOTIFICATION_QUICK_REPLY.SENT'));
  } catch (e) {
    sending.value = false;
    // Erro visível com o motivo (status HTTP/mensagem do servidor) e
    // texto preservado na caixinha: nada some em silêncio.
    const detail =
      e?.response?.data?.error ||
      (e?.response?.status ? `HTTP ${e.response.status}` : e?.message);
    // eslint-disable-next-line no-console
    console.error('Notification quick reply failed:', detail);
    error.value = detail
      ? t('CONVERSATION.NOTIFICATION_QUICK_REPLY.ERROR_DETAIL', { detail })
      : t('CONVERSATION.NOTIFICATION_QUICK_REPLY.ERROR');
  }
};

const onServiceWorkerMessage = event => {
  if (event.data?.type === 'notification-quick-reply') {
    open(event.data);
  }
};

// Reserva sem service worker (pushHelper): o clique na notificação
// direta dispara este evento na própria aba para abrir a mesma caixinha.
const onQuickReplyEvent = event => open(event.detail);

const onKeydown = event => {
  if (event.key === 'Escape' && visible.value) close();
};

onMounted(() => {
  navigator.serviceWorker?.addEventListener(
    'message',
    onServiceWorkerMessage
  );
  document.addEventListener('keydown', onKeydown);
  window.addEventListener('notification-quick-reply', onQuickReplyEvent);
  const params = new URLSearchParams(window.location.search);
  const quickReplyId = params.get('quick_reply');
  if (quickReplyId) {
    open({
      accountId: params.get('quick_reply_account') || null,
      conversationId: quickReplyId,
      title: params.get('quick_reply_title') || '',
      body: params.get('quick_reply_body') || '',
      draft: params.get('quick_reply_draft') || '',
    });
    params.delete('quick_reply');
    params.delete('quick_reply_account');
    params.delete('quick_reply_title');
    params.delete('quick_reply_body');
    params.delete('quick_reply_draft');
    const query = params.toString();
    window.history.replaceState(
      null,
      '',
      `${window.location.pathname}${query ? `?${query}` : ''}`
    );
  }
});

onBeforeUnmount(() => {
  navigator.serviceWorker?.removeEventListener(
    'message',
    onServiceWorkerMessage
  );
  document.removeEventListener('keydown', onKeydown);
  window.removeEventListener('notification-quick-reply', onQuickReplyEvent);
});
</script>

<template>
  <div
    v-if="visible"
    class="fixed inset-0 z-[100] flex items-end justify-center p-3 sm:items-center"
    role="dialog"
    aria-modal="true"
  >
    <button
      type="button"
      class="absolute inset-0 bg-n-background/70"
      :aria-label="t('CONVERSATION.NOTIFICATION_QUICK_REPLY.CLOSE')"
      @click="close"
    />
    <div
      class="relative w-full max-w-md rounded-2xl border border-n-weak bg-n-solid-1 p-4 shadow-xl"
    >
      <div class="flex items-start justify-between gap-3">
        <div class="min-w-0">
          <p class="truncate text-sm font-semibold text-n-slate-12">
            {{ title || t('CONVERSATION.NOTIFICATION_QUICK_REPLY.TITLE') }}
          </p>
          <p
            v-if="preview"
            class="mt-1 line-clamp-2 text-sm text-n-slate-11"
          >
            {{ preview }}
          </p>
        </div>
        <button
          type="button"
          class="shrink-0 rounded-lg px-2 py-1 text-n-slate-11 hover:bg-n-alpha-2"
          :aria-label="t('CONVERSATION.NOTIFICATION_QUICK_REPLY.CLOSE')"
          @click="close"
        >
          ✕
        </button>
      </div>
      <textarea
        ref="textarea"
        v-model="message"
        rows="3"
        class="mt-3 w-full resize-none rounded-xl border border-n-weak bg-n-background px-3 py-2 text-sm text-n-slate-12 outline-none focus:border-n-brand"
        :placeholder="t('CONVERSATION.REPLYBOX.COMPACT.PLACEHOLDER')"
        @keydown.enter.exact.prevent="send"
      />
      <p v-if="error" class="mt-2 text-sm text-n-ruby-11">{{ error }}</p>
      <div class="mt-3 flex justify-end gap-2">
        <button
          type="button"
          class="rounded-lg px-3 py-2 text-sm font-medium text-n-slate-11 hover:bg-n-alpha-2"
          @click="close"
        >
          {{ t('CONVERSATION.NOTIFICATION_QUICK_REPLY.CANCEL') }}
        </button>
        <button
          type="button"
          class="rounded-lg bg-n-brand px-4 py-2 text-sm font-semibold text-white disabled:opacity-50"
          :disabled="sending || !message.trim()"
          @click="send"
        >
          {{
            sending
              ? t('CONVERSATION.NOTIFICATION_QUICK_REPLY.SENDING')
              : t('CONVERSATION.REPLYBOX.SEND')
          }}
        </button>
      </div>
    </div>
  </div>
</template>
