/* eslint-disable no-console */
import NotificationSubscriptions from '../api/notificationSubscription';
import auth from '../api/auth';

export const verifyServiceWorkerExistence = (callback = () => {}) => {
  if (window.chatwootConfig?.isNativeApp) return;

  if (!('serviceWorker' in navigator)) {
    // Service Worker isn't supported on this browser, disable or hide UI.
    return;
  }

  if (!('PushManager' in window)) {
    // Push isn't supported on this browser, disable or hide UI.
    return;
  }

  navigator.serviceWorker
    .register('/sw.js')
    .then(registration => callback(registration))
    .catch(registrationError => {
      // eslint-disable-next-line
      console.log('SW registration failed: ', registrationError);
    });
};

export const hasPushPermissions = () => {
  if ('Notification' in window) {
    return Notification.permission === 'granted';
  }
  return false;
};

const generateKeys = str =>
  btoa(String.fromCharCode.apply(null, new Uint8Array(str)))
    .replace(/\+/g, '-')
    .replace(/\//g, '_');

export const getPushSubscriptionPayload = subscription => ({
  subscription_type: 'browser_push',
  subscription_attributes: {
    endpoint: subscription.endpoint,
    p256dh: generateKeys(subscription.getKey('p256dh')),
    auth: generateKeys(subscription.getKey('auth')),
  },
});

export const sendRegistrationToServer = subscription => {
  if (auth.hasAuthCookie()) {
    return NotificationSubscriptions.create(
      getPushSubscriptionPayload(subscription)
    );
  }
  return null;
};

const sameApplicationServerKey = (subscription, vapidPublicKey) => {
  const currentKey = subscription?.options?.applicationServerKey;
  if (!currentKey || !vapidPublicKey) return false;
  const current = new Uint8Array(currentKey);
  const expected = new Uint8Array(vapidPublicKey);
  return (
    current.length === expected.length &&
    current.every((byte, index) => byte === expected[index])
  );
};

// Assina o push de verdade. Qualquer falha aqui antes caía na mensagem
// genérica em inglês "This browser does not support desktop notification",
// mesmo no Chrome com suporte total: assinatura antiga com outra chave
// VAPID (InvalidStateError), service worker ainda não registrado ou erro
// ao salvar no servidor. Agora cada causa é tratada ou reportada com o
// motivo certo para a tela mostrar em português.
const subscribeToPush = async () => {
  const vapidPublicKey = window.chatwootConfig.vapidPublicKey;
  // Garante o service worker registrado antes de esperar por ele: sem
  // registro, serviceWorker.ready nunca resolve e nada acontece.
  await navigator.serviceWorker.register('/sw.js');
  const registration = await navigator.serviceWorker.ready;

  const existing = await registration.pushManager.getSubscription();
  if (existing && sameApplicationServerKey(existing, vapidPublicKey)) {
    return existing;
  }
  if (existing) {
    // Chave VAPID mudou desde a assinatura antiga: sem cancelar a antiga,
    // o Chrome recusa assinar de novo e a ativação nunca completa.
    await existing.unsubscribe();
  }

  try {
    return await registration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: vapidPublicKey,
    });
  } catch (error) {
    if (error?.name !== 'InvalidStateError') throw error;
    const stale = await registration.pushManager.getSubscription();
    await stale?.unsubscribe();
    return registration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: vapidPublicKey,
    });
  }
};

export const registerSubscription = (
  onSuccess = () => {},
  onError = () => {}
) => {
  if (!window.chatwootConfig.vapidPublicKey) {
    onError(new Error('missing_vapid_key'));
    return;
  }
  subscribeToPush()
    .then(sendRegistrationToServer)
    .then(() => {
      onSuccess();
    })
    .catch(error => {
      // eslint-disable-next-line no-console
      console.error('Push subscription registration failed:', error);
      onError(error);
    });
};

export const getNotificationPermission = () => {
  if (!('Notification' in window)) return 'unsupported';
  return Notification.permission;
};

// Notificação de teste disparada pelo próprio navegador (service worker):
// prova na hora se a janelinha do Chrome sobe, sem depender de mensagem nova.
export const showTestNotification = async (title, body) => {
  if (getNotificationPermission() !== 'granted') return false;
  const registration = await navigator.serviceWorker.ready;
  await registration.showNotification(title, {
    body,
    icon: '/favicon-512x512.png',
    badge: '/favicon-96x96.png',
    tag: 'chatwoot-test-notification',
  });
  return true;
};

export const requestPushPermissions = ({ onSuccess, onError = () => {} }) => {
  if (!window.isSecureContext) {
    // Sem HTTPS o navegador nem oferece notificação: motivo certo, em vez
    // de dizer que o navegador não suporta.
    onError(new Error('insecure_context'));
  } else if (!('Notification' in window)) {
    // eslint-disable-next-line no-console
    console.warn('Notification is not supported');
    onError(new Error('unsupported'));
  } else if (Notification.permission === 'granted') {
    registerSubscription(onSuccess, onError);
  } else if (Notification.permission === 'denied') {
    // Bloqueado no navegador: avisar em vez de falhar em silêncio.
    onError(new Error('denied'));
  } else {
    Notification.requestPermission(permission => {
      if (permission === 'granted') {
        registerSubscription(onSuccess, onError);
      } else {
        onError(new Error(permission));
      }
    });
  }
};
