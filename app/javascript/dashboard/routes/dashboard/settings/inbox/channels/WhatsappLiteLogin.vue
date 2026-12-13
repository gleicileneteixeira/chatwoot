<script setup>
import { ref, computed, onMounted, onBeforeUnmount } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  inboxId: {
    type: Number,
    required: true,
  },
});

const POLL_INTERVAL_MS = 3000;

const { t } = useI18n();
const store = useStore();

const loginState = ref(null);
const wahaError = ref(false);
const isRequestingQr = ref(false);
const isLoggingOut = ref(false);

let pollTimer = null;
let isFetchingState = false;
let pollFailures = 0;
let nextPollAt = 0;

const state = computed(() => loginState.value?.state || '');
const phone = computed(() => loginState.value?.phone || '');
const username = computed(() => loginState.value?.username || '');
const account = computed(() => phone.value || username.value);
// WAHA returns the QR as a bare base64 string; if it ever arrives as a
// full data URL already, use it as-is instead of prefixing it twice.
const qrSrc = computed(() => {
  const qrImage = loginState.value?.qr_image || '';
  if (!qrImage) return '';
  return qrImage.startsWith('data:') ? qrImage : `data:image/png;base64,${qrImage}`;
});
const isConnected = computed(() => state.value === 'open');

const stopPolling = () => {
  if (pollTimer) {
    clearInterval(pollTimer);
    pollTimer = null;
  }
};

const fetchState = async () => {
  // Sem sobrepor pedidos se a ponte/WAHA demorar mais que o intervalo.
  if (isFetchingState) return;
  isFetchingState = true;
  try {
    const data = await store.dispatch(
      'inboxes/getWhatsappLiteLoginState',
      props.inboxId
    );
    wahaError.value = Boolean(data.error);
    pollFailures = data.error ? pollFailures + 1 : 0;
    loginState.value = data.error ? null : data;
    if (data.state === 'open') {
      stopPolling();
    }
  } catch (error) {
    wahaError.value = true;
    pollFailures += 1;
  } finally {
    isFetchingState = false;
    // Com a ponte/WAHA fora do ar, espaça as tentativas (3s -> até 30s)
    // em vez de bater 20x/minuto para sempre.
    const backoff = Math.min(pollFailures, 10) * POLL_INTERVAL_MS;
    nextPollAt = Date.now() + backoff;
  }
};

const startPolling = () => {
  stopPolling();
  pollTimer = setInterval(() => {
    if (document.hidden || Date.now() < nextPollAt) return;
    fetchState();
  }, POLL_INTERVAL_MS);
};

const requestQr = async () => {
  isRequestingQr.value = true;
  try {
    const ok = await store.dispatch(
      'inboxes/requestWhatsappLiteLoginQr',
      props.inboxId
    );
    if (!ok) {
      useAlert(t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.QR_ERROR'));
      return;
    }
    await fetchState();
  } finally {
    isRequestingQr.value = false;
  }
};

const logout = async () => {
  if (!window.confirm(t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.LOGOUT_CONFIRM'))) {
    return;
  }
  isLoggingOut.value = true;
  try {
    const ok = await store.dispatch(
      'inboxes/logoutWhatsappLite',
      props.inboxId
    );
    if (!ok) {
      useAlert(t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.LOGOUT_ERROR'));
      return;
    }
    await fetchState();
    if (!isConnected.value) {
      startPolling();
    }
  } finally {
    isLoggingOut.value = false;
  }
};

onMounted(async () => {
  await fetchState();
  if (!isConnected.value) {
    startPolling();
  }
});

onBeforeUnmount(stopPolling);
</script>

<template>
  <div class="flex flex-col gap-4">
    <h3 class="text-sm font-medium text-n-slate-12">
      {{ $t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.TITLE') }}
    </h3>

    <div
      v-if="wahaError"
      class="flex items-center px-3 py-2 text-sm border rounded-xl bg-n-amber-3 border-n-amber-4 text-n-amber-11"
    >
      <span>{{
        $t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.WAHA_ERROR')
      }}</span>
    </div>

    <div
      v-if="isConnected"
      class="flex items-center justify-between gap-3 px-3 py-2 text-sm border rounded-xl bg-n-teal-3 border-n-teal-4 text-n-teal-11"
    >
      <span>{{
        account
          ? $t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.CONNECTED', { account })
          : $t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.CONNECTED_NO_ACCOUNT')
      }}</span>
      <NextButton
        slate
        outline
        type="button"
        :is-loading="isLoggingOut"
        :label="$t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.LOGOUT_BUTTON')"
        @click="logout()"
      />
    </div>

    <div v-else-if="qrSrc" class="flex flex-col items-center gap-3">
      <img
        :src="qrSrc"
        :alt="$t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.QR_ALT')"
        class="w-64 h-64 rounded-xl border border-n-slate-6 bg-n-solid-1"
      />
      <p class="text-sm text-n-slate-11 text-center">
        {{ $t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.SCAN_QR') }}
      </p>
      <NextButton
        slate
        outline
        type="button"
        :is-loading="isRequestingQr"
        :label="
          $t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.REFRESH_QR_BUTTON')
        "
        @click="requestQr()"
      />
    </div>

    <div v-else class="flex flex-col items-start gap-3">
      <p class="text-sm text-n-slate-11">
        {{ $t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.WAITING') }}
      </p>
      <NextButton
        slate
        outline
        type="button"
        :is-loading="isRequestingQr"
        :label="
          $t('INBOX_MGMT.ADD.WHATSAPP_LITE.LOGIN.REQUEST_QR_BUTTON')
        "
        @click="requestQr()"
      />
    </div>
  </div>
</template>
