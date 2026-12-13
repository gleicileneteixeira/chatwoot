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

const dismiss = () => {
  isDismissed.value = true;
  LocalStorage.set(dismissalKey.value, true);
};

onMounted(() => {
  isDismissed.value = Boolean(LocalStorage.get(dismissalKey.value));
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
      class="mx-2 mt-2 mb-1 flex min-h-16 items-center gap-3 rounded-2xl border border-n-brand/20 bg-n-brand/10 px-3 py-2.5 text-n-slate-12 dark:bg-n-brand/15"
    >
      <span
        class="i-lucide-smartphone size-7 flex-shrink-0 text-n-brand"
        aria-hidden="true"
      />
      <div class="min-w-0 flex-1 text-sm leading-5">
        <p class="m-0 font-medium">
          {{ $t('CHAT_LIST.INSTALL_APP.TITLE') }}
        </p>
        <button
          v-if="deferredPrompt"
          type="button"
          class="font-semibold text-n-brand hover:underline"
          @click="install"
        >
          {{ $t('CHAT_LIST.INSTALL_APP.INSTALL') }}
        </button>
        <p v-else class="m-0 text-n-slate-11">
          {{ $t('CHAT_LIST.INSTALL_APP.IOS_INSTRUCTIONS') }}
        </p>
      </div>
      <button
        type="button"
        class="grid size-8 flex-shrink-0 place-items-center rounded-lg text-n-slate-11 transition-colors hover:bg-n-brand/10 hover:text-n-brand"
        :aria-label="$t('CHAT_LIST.INSTALL_APP.CLOSE')"
        @click="dismiss"
      >
        <span class="i-lucide-x size-5" aria-hidden="true" />
      </button>
    </div>
  </div>
</template>
