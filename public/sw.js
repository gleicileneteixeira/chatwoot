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

self.addEventListener('push', event => {
  let notification = event.data && event.data.json();
  if (!notification) return;

  updateAppBadge(notification.unread_count);

  event.waitUntil(
    self.registration.showNotification(notification.title, {
      body: notification.body,
      icon: notification.icon,
      badge: notification.badge,
      // Tag por conversa: a mensagem nova substitui a notificação anterior
      // da mesma conversa (agrupa, estilo WhatsApp) e renotify faz alertar
      // de novo mesmo substituindo.
      tag: notification.tag,
      renotify: Boolean(notification.renotify),
      data: {
        url: notification.url,
      },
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
