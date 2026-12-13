<script setup>
import { ref, computed, onBeforeUnmount } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import {
  isAConversationRoute,
  isAInboxViewRoute,
  isNotificationRoute,
} from 'dashboard/helper/routeHelpers';
import { useEventListener } from '@vueuse/core';

import Button from 'dashboard/components-next/button/Button.vue';

const { t } = useI18n();
const route = useRoute();

const RECONNECTED_BANNER_TIMEOUT = 2000;
// Quedas rápidas do websocket (deploy, troca de rede, aba acordando) se
// resolvem sozinhas em segundos. A faixa só aparece se a desconexão for
// contínua por este tempo; reconectar antes disso não mostra nada.
const DISCONNECTED_BANNER_DELAY_MS = 2 * 60 * 1000;

const showNotification = ref(false);
const isDisconnected = ref(false);
const isOffline = ref(!navigator.onLine);
const isReconnecting = ref(false);
const isReconnected = ref(false);
let reconnectTimeout = null;
let disconnectedBannerTimeout = null;
let bannerDismissed = false;

const bannerText = computed(() => {
  if (isReconnecting.value) return t('NETWORK.NOTIFICATION.RECONNECTING');
  if (isReconnected.value) return t('NETWORK.NOTIFICATION.RECONNECT_SUCCESS');
  return t('NETWORK.NOTIFICATION.OFFLINE');
});

const iconName = computed(() => (isReconnected.value ? 'wifi' : 'wifi-off'));
const canRefresh = computed(
  () => !isReconnecting.value && !isReconnected.value
);

const refreshPage = () => {
  window.location.reload();
};

const isOutageOngoing = () => isDisconnected.value || isOffline.value;

const cancelDisconnectedBanner = () => {
  clearTimeout(disconnectedBannerTimeout);
  disconnectedBannerTimeout = null;
};

const scheduleDisconnectedBanner = () => {
  // Eventos repetidos da mesma queda não reiniciam a contagem: o que conta
  // é o tempo contínuo desconectado desde a primeira queda.
  if (disconnectedBannerTimeout || showNotification.value || bannerDismissed) {
    return;
  }

  disconnectedBannerTimeout = setTimeout(() => {
    disconnectedBannerTimeout = null;
    if (isOutageOngoing() && !bannerDismissed) {
      isReconnected.value = false;
      showNotification.value = true;
    }
  }, DISCONNECTED_BANNER_DELAY_MS);
};

const startOutage = () => {
  // Queda nova logo depois do "conectado": esconde a faixa e recomeça a
  // contagem, em vez de trocar o texto na hora.
  if (isReconnected.value) {
    showNotification.value = false;
  }
  isReconnected.value = false;
  clearTimeout(reconnectTimeout);
  scheduleDisconnectedBanner();
};

const closeNotification = () => {
  showNotification.value = false;
  isReconnected.value = false;
  clearTimeout(reconnectTimeout);
  // Fechar durante a queda silencia o aviso até a próxima desconexão.
  if (isOutageOngoing()) {
    bannerDismissed = true;
    cancelDisconnectedBanner();
  }
};

const isInAnyOfTheRoutes = routeName => {
  return (
    isAConversationRoute(routeName, true) ||
    isAInboxViewRoute(routeName, true) ||
    isNotificationRoute(routeName, true)
  );
};

const updateWebsocketStatus = () => {
  isDisconnected.value = true;
  isReconnecting.value = false;
  startOutage();
};

const handleReconnectionCompleted = () => {
  isDisconnected.value = false;
  isReconnecting.value = false;
  cancelDisconnectedBanner();

  if (isOffline.value) {
    startOutage();
    return;
  }

  bannerDismissed = false;

  // Reconexão rápida: a faixa nunca apareceu, então nem o "conectado"
  // aparece. O sucesso só é mostrado para quem viu o aviso de queda.
  if (!showNotification.value) {
    isReconnected.value = false;
    return;
  }

  isReconnected.value = true;
  reconnectTimeout = setTimeout(closeNotification, RECONNECTED_BANNER_TIMEOUT);
};

const handleReconnecting = () => {
  // O websocket voltou e os dados estão sincronizando: a queda acabou,
  // então a contagem para. A faixa de "reconectando" só aparece se o
  // aviso de desconectado já estava na tela.
  cancelDisconnectedBanner();

  if (isInAnyOfTheRoutes(route.name)) {
    if (showNotification.value) {
      isReconnecting.value = true;
      isReconnected.value = false;
    }
  } else {
    handleReconnectionCompleted();
  }
};

const updateOnlineStatus = event => {
  if (event.type === 'offline') {
    isOffline.value = true;
    startOutage();
  } else if (event.type === 'online') {
    isOffline.value = false;
    // Se o websocket continua caído, a queda continua e a contagem segue.
    if (!isDisconnected.value) {
      handleReconnectionCompleted();
    }
  }
};

useEventListener('online', updateOnlineStatus);
useEventListener('offline', updateOnlineStatus);
useEmitter(BUS_EVENTS.WEBSOCKET_DISCONNECT, updateWebsocketStatus);
useEmitter(
  BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED,
  handleReconnectionCompleted
);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, handleReconnecting);

if (isOffline.value) {
  scheduleDisconnectedBanner();
}

onBeforeUnmount(() => {
  clearTimeout(reconnectTimeout);
  cancelDisconnectedBanner();
});
</script>

<template>
  <transition name="network-notification-fade" tag="div">
    <div v-show="showNotification" class="fixed z-50 top-2 left-2 group">
      <div
        class="relative flex items-center justify-between w-full px-2 py-1 bg-n-amber-4 dark:bg-n-amber-8 rounded-lg shadow-lg"
      >
        <fluent-icon :icon="iconName" class="text-n-amber-12" size="18" />
        <span class="px-2 text-xs font-medium tracking-wide text-n-amber-12">
          {{ bannerText }}
        </span>
        <Button
          v-if="canRefresh"
          ghost
          sm
          amber
          icon="i-lucide-refresh-ccw"
          :title="$t('NETWORK.BUTTON.REFRESH')"
          class="!text-n-amber-12 dark:!text-n-amber-9"
          @click="refreshPage"
        />

        <Button
          ghost
          sm
          amber
          icon="i-lucide-x"
          class="!text-n-amber-12 dark:!text-n-amber-9"
          @click="closeNotification"
        />
      </div>
    </div>
  </transition>
</template>
