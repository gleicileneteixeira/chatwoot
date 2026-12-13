/* eslint-disable no-restricted-globals, no-console */
/* globals clients */

// Bolinha com número no ícone do app instalado (PWA). Suportado no iOS
// 16.4+ e em navegadores Chromium; no Android quem decide a bolinha é o
// launcher do aparelho, então aqui é só tentar e ignorar se não houver.
const updateAppBadge = count => {
  if (!('setAppBadge' in navigator) || typeof count !== 'number') return;
  const action =
    count > 0 ? navigator.setAppBadge(count) : navigator.clearAppBadge();
  if (action && action.catch) action.catch(() => {});
};

// Assume na hora quando uma versão nova do sw.js chega: sem skipWaiting +
// clients.claim, a versão nova fica esperando todas as abas fecharem — e a
// aba do atendimento quase nunca fecha, então a correção nunca entrava.
self.addEventListener('install', () => {
  self.skipWaiting();
});

self.addEventListener('activate', event => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('push', event => {
  let notification = {};
  try {
    notification = (event.data && event.data.json()) || {};
  } catch (error) {
    // Payload ilegível não pode engolir o aviso: com userVisibleOnly, push
    // sem showNotification faz o Chrome mostrar um aviso genérico ou punir
    // a inscrição. Mostra o aviso padrão abaixo.
    console.error('Push payload parse failed:', error);
  }

  updateAppBadge(notification.unread_count);

  event.waitUntil(
    clients
      .matchAll({ type: 'window', includeUncontrolled: true })
      .then(windowClients => {
        // Aba do app visível: a janelinha já subiu pelo tempo real
        // (showLocalNotification) com a mesma tag. Substitui sem renotify
        // para não tocar duas vezes pela mesma mensagem. Sem aba visível
        // (segundo plano ou fechada), renotify alerta de verdade.
        const hasVisibleClient = windowClients.some(
          client => client.visibilityState === 'visible'
        );
        return self.registration.showNotification(
          notification.title || 'Nova mensagem',
          {
            body: notification.body || '',
            icon: notification.icon || '/favicon-512x512.png',
            badge: notification.badge || '/favicon-96x96.png',
            // Tag por conversa: a mensagem nova substitui a notificação
            // anterior da mesma conversa (agrupa, estilo WhatsApp).
            tag: notification.tag,
            renotify: hasVisibleClient
              ? false
              : Boolean(notification.renotify),
            data: {
              url: notification.url || '/',
            },
          }
        );
      })
  );
});

self.addEventListener('notificationclick', event => {
  let notification = event.notification;
  notification.close();

  const targetUrl = new URL(
    notification.data.url || '/',
    self.location.origin
  ).href;

  event.waitUntil(
    clients
      .matchAll({ type: 'window', includeUncontrolled: true })
      .then(windowClients => {
        // Reaproveita uma aba já aberta do app: foca e navega para a
        // conversa, em vez de abrir aba nova a cada clique.
        const appClient =
          windowClients.find(client => client.url === targetUrl) ||
          windowClients.find(client =>
            client.url.startsWith(`${self.location.origin}/app/`)
          ) ||
          windowClients.find(client =>
            client.url.startsWith(self.location.origin)
          );

        if (appClient) {
          return appClient.focus().then(focusedClient => {
            const client = focusedClient || appClient;
            if (client.url !== targetUrl && 'navigate' in client) {
              return client.navigate(targetUrl).catch(() => {
                if (clients.openWindow) return clients.openWindow(targetUrl);
                return undefined;
              });
            }
            return undefined;
          });
        }
        if (clients.openWindow) {
          return clients.openWindow(targetUrl);
        }
        return undefined;
      })
  );
});
