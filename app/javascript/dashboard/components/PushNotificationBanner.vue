<script setup>
import { computed, onMounted, onUnmounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import {
  registerServiceWorker,
  requestPushPermissions,
} from 'dashboard/helper/pushHelper';
import { LocalStorage } from 'shared/helpers/localStorage';

const props = defineProps({
  accountId: {
    type: [Number, String],
    default: '',
  },
});

const { t } = useI18n();
const permission = ref('granted');
const hasPushSubscription = ref(true);
const isCheckingPushState = ref(true);
const isDismissed = ref(false);
const isActivating = ref(false);
const activationFailed = ref(false);
let verifiedSubscription = false;

const dismissalKey = computed(
  () => `push-notification-banner-dismissed-${props.accountId || 'global'}`
);

const isPushSupported = computed(
  () =>
    typeof window !== 'undefined' &&
    'Notification' in window &&
    'serviceWorker' in window.navigator &&
    'PushManager' in window &&
    Boolean(window.chatwootConfig?.vapidPublicKey)
);

// Quem já ativou (permissão concedida) não vê o aviso de novo: se a
// inscrição push sumiu, ela é refeita em silêncio no syncPushState. Mas se
// essa refeitura FALHAR, o aviso volta com botão de tentar de novo — antes
// a falha era engolida e a pessoa achava que estava ativado sem estar.
const shouldShow = computed(
  () =>
    isPushSupported.value &&
    !isCheckingPushState.value &&
    (permission.value === 'default' || activationFailed.value) &&
    !isDismissed.value
);

const syncPushState = async () => {
  if (!isPushSupported.value) {
    isCheckingPushState.value = false;
    return;
  }

  permission.value = window.Notification.permission;
  if (permission.value !== 'granted') {
    hasPushSubscription.value = false;
    isCheckingPushState.value = false;
    return;
  }

  try {
    // Registra antes de olhar: serviceWorker.ready sem registro nunca
    // resolve e a faixa ficava escondida para sempre.
    const registration = await registerServiceWorker();
    const subscription = await registration.pushManager.getSubscription();
    hasPushSubscription.value = Boolean(subscription);
    if (!subscription || !verifiedSubscription) {
      // Permissão já concedida: refazer a inscrição que falta e, uma vez
      // por abertura, confirmar que ela está salva no servidor (inscrição
      // só no navegador, sem linha no servidor, nunca recebe push).
      verifiedSubscription = true;
      requestPushPermissions({
        onSuccess: () => {
          hasPushSubscription.value = true;
          activationFailed.value = false;
        },
        onError: error => {
          // eslint-disable-next-line no-console
          console.error('Push activation failed:', error);
          activationFailed.value = true;
        },
      });
    }
  } catch (error) {
    // eslint-disable-next-line no-console
    console.error('Push state check failed:', error);
    hasPushSubscription.value = false;
    activationFailed.value = true;
  } finally {
    isCheckingPushState.value = false;
  }
};

// Dispensar adia o aviso por 7 dias, não para sempre: sem permissão a
// janelinha de notificação nunca sobe, então o convite precisa voltar.
const DISMISSAL_SNOOZE_MS = 7 * 24 * 60 * 60 * 1000;

const dismiss = () => {
  isDismissed.value = true;
  LocalStorage.set(dismissalKey.value, Date.now());
};

const isDismissalActive = () => {
  const dismissedAt = Number(LocalStorage.get(dismissalKey.value));
  // Valor antigo (true) vira NaN/1 e conta como vencido: mostra de novo.
  return (
    Number.isFinite(dismissedAt) &&
    dismissedAt > 0 &&
    Date.now() - dismissedAt < DISMISSAL_SNOOZE_MS
  );
};

const activate = async () => {
  if (permission.value === 'denied') {
    useAlert(t('CHAT_LIST.PUSH_NOTIFICATIONS.BLOCKED'));
    return;
  }

  isActivating.value = true;
  const updatedPermission =
    permission.value === 'granted'
      ? 'granted'
      : await window.Notification.requestPermission();
  permission.value = updatedPermission;

  if (updatedPermission !== 'granted') {
    isActivating.value = false;
    return;
  }

  requestPushPermissions({
    onSuccess: () => {
      isActivating.value = false;
      hasPushSubscription.value = true;
      activationFailed.value = false;
      // Ativou: não mostrar o aviso de novo neste navegador.
      dismiss();
    },
    onError: error => {
      isActivating.value = false;
      activationFailed.value = true;
      const reason = error?.message;
      useAlert(
        t(
          reason === 'insecure_context'
            ? 'CHAT_LIST.PUSH_NOTIFICATIONS.INSECURE'
            : reason === 'unsupported'
              ? 'CHAT_LIST.PUSH_NOTIFICATIONS.UNSUPPORTED'
              : 'CHAT_LIST.PUSH_NOTIFICATIONS.FAILED'
        )
      );
    },
  });
};

onMounted(() => {
  isDismissed.value = isDismissalActive();
  syncPushState();
  window.addEventListener('focus', syncPushState);
});

onUnmounted(() => window.removeEventListener('focus', syncPushState));
</script>

<template>
  <div class="contents">
    <div
      v-if="shouldShow"
      role="status"
      aria-live="polite"
      class="mx-2 mt-1.5 mb-0.5 flex min-h-9 items-center gap-2 rounded-xl border border-n-brand/20 bg-n-brand/10 px-2.5 py-1 text-n-slate-12 dark:bg-n-brand/15"
    >
      <span
        class="i-lucide-bell-off size-4 flex-shrink-0 text-n-brand"
        aria-hidden="true"
      />
      <div class="flex min-w-0 flex-1 items-center gap-2 text-xs leading-4">
        <p class="m-0 font-medium">
          {{
            $t(
              activationFailed
                ? 'CHAT_LIST.PUSH_NOTIFICATIONS.FAILED'
                : 'CHAT_LIST.PUSH_NOTIFICATIONS.DISABLED'
            )
          }}
        </p>
        <button
          type="button"
          class="font-semibold text-n-brand hover:underline disabled:cursor-wait disabled:opacity-60"
          :disabled="isActivating"
          @click="activate"
        >
          {{ $t('CHAT_LIST.PUSH_NOTIFICATIONS.ACTIVATE') }}
        </button>
      </div>
      <button
        type="button"
        class="grid size-6 flex-shrink-0 place-items-center rounded-md text-n-slate-11 transition-colors hover:bg-n-brand/10 hover:text-n-brand"
        :aria-label="$t('CHAT_LIST.PUSH_NOTIFICATIONS.CLOSE')"
        @click="dismiss"
      >
        <span class="i-lucide-x size-4" aria-hidden="true" />
      </button>
    </div>
  </div>
</template>
