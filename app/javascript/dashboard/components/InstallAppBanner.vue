<script setup>
import { computed, onMounted, onUnmounted, ref } from 'vue';
import { LocalStorage } from 'shared/helpers/localStorage';

// Sugestão de instalar o PWA: no Android/Chrome usa o beforeinstallprompt;
// no iPhone (Safari não tem esse evento) mostra a instrução curta de
// Compartilhar → Adicionar à Tela de Início. Some quando já está instalado
// (standalone) ou quando a pessoa dispensa.
const props = defineProps({
  accountId: {
    type: [Number, String],
    default: '',
  },
});

const deferredPrompt = ref(null);
const isDismissed = ref(false);
const isInstalled = ref(false);

const dismissalKey = computed(
  () => `install-app-banner-dismissed-${props.accountId || 'global'}`
);

const isStandalone = () =>
  window.matchMedia('(display-mode: standalone)').matches ||
  window.navigator.standalone === true;

const isIosSafari = computed(() => {
  const ua = window.navigator.userAgent;
  const isIos = /iPhone|iPad|iPod/.test(ua);
  const isSafari = /Safari/.test(ua) && !/CriOS|FxiOS|EdgiOS/.test(ua);
  return isIos && isSafari;
});

const shouldShow = computed(
  () =>
    !isDismissed.value &&
    !isInstalled.value &&
    (Boolean(deferredPrompt.value) || isIosSafari.value)
);

const onBeforeInstallPrompt = event => {
  event.preventDefault();
  deferredPrompt.value = event;
};

const onAppInstalled = () => {
  isInstalled.value = true;
  deferredPrompt.value = null;
};

const install = async () => {
  if (!deferredPrompt.value) return;
  deferredPrompt.value.prompt();
  const { outcome } = await deferredPrompt.value.userChoice;
  deferredPrompt.value = null;
  if (outcome === 'accepted') isInstalled.value = true;
};

const DISMISS_DAYS = 30;

const dismiss = () => {
  isDismissed.value = true;
  LocalStorage.set(dismissalKey.value, Date.now());
};

onMounted(() => {
  const dismissedAt = LocalStorage.get(dismissalKey.value);
  // Valor antigo (true) era dispensa permanente: continua dispensado.
  // Valor novo é o instante do fechamento: só volta depois de 30 dias.
  isDismissed.value =
    dismissedAt === true ||
    (typeof dismissedAt === 'number' &&
      Date.now() - dismissedAt < DISMISS_DAYS * 24 * 60 * 60 * 1000);
  isInstalled.value = isStandalone();
  window.addEventListener('beforeinstallprompt', onBeforeInstallPrompt);
  window.addEventListener('appinstalled', onAppInstalled);
});

onUnmounted(() => {
  window.removeEventListener('beforeinstallprompt', onBeforeInstallPrompt);
  window.removeEventListener('appinstalled', onAppInstalled);
});
</script>

<template>
  <div class="contents">
    <div
      v-if="shouldShow"
      role="status"
      aria-live="polite"
      class="mx-2 mt-1.5 mb-1 flex h-10 items-center gap-2 rounded-full border border-n-brand/20 bg-n-brand/10 pr-1 pl-3 text-n-slate-12 dark:bg-n-brand/15"
    >
      <span
        class="i-lucide-smartphone size-5 flex-shrink-0 text-n-brand"
        aria-hidden="true"
      />
      <p
        class="m-0 min-w-0 flex-1 truncate text-[13px] leading-5 font-medium"
        :title="
          deferredPrompt
            ? $t('CHAT_LIST.INSTALL_APP.TITLE')
            : $t('CHAT_LIST.INSTALL_APP.IOS_INSTRUCTIONS')
        "
      >
        {{
          deferredPrompt
            ? $t('CHAT_LIST.INSTALL_APP.TITLE_SHORT')
            : $t('CHAT_LIST.INSTALL_APP.IOS_INSTRUCTIONS')
        }}
      </p>
      <button
        v-if="deferredPrompt"
        type="button"
        class="h-8 flex-shrink-0 rounded-full bg-n-brand px-3 text-[13px] font-semibold whitespace-nowrap text-white transition hover:brightness-110"
        @click="install"
      >
        {{ $t('CHAT_LIST.INSTALL_APP.INSTALL_SHORT') }}
      </button>
      <button
        type="button"
        class="grid size-8 flex-shrink-0 place-items-center rounded-full text-n-slate-11 transition-colors hover:bg-n-brand/10 hover:text-n-brand"
        :aria-label="$t('CHAT_LIST.INSTALL_APP.CLOSE')"
        @click="dismiss"
      >
        <span class="i-lucide-x size-5" aria-hidden="true" />
      </button>
    </div>
  </div>
</template>
