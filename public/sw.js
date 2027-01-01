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
self.addEventListener('install', event => {
  event.waitUntil(self.skipWaiting());
});

// A página manda isto quando encontra um worker esperando sem assumir
// (registro preso de uma versão antiga): assume na hora.
self.addEventListener('message', event => {
  if (event.data?.type === 'SKIP_WAITING') {
    self.skipWaiting();
  }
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
        // Mesmos botões do caminho com a aba aberta (pushHelper.js):
        // Responder + Abrir conversa sempre que houver conversa.
        // maxActions indefinido não derruba os botões (assume 2, o
        // navegador corta o que não couber); só 0 de verdade fica sem.
        // Se o payload vier sem os ids, eles saem do endereço da
        // conversa — sem isso o botão sumia só neste caminho.
        const urlMatch = (notification.url || '').match(
          /\/accounts\/(\d+)\/conversations\/(\d+)/
        );
        const accountId =
          notification.account_id || (urlMatch && Number(urlMatch[1]));
        const conversationId =
          notification.conversation_id || (urlMatch && Number(urlMatch[2]));
        const maxActions = self.Notification?.maxActions ?? 2;
        return self.registration.showNotification(
          notification.title || 'Nova mensagem',
          {
            body: notification.body || '',
            icon: notification.icon || '/favicon-512x512.png?v=atto43',
            badge: notification.badge || '/favicon-96x96.png?v=atto43',
            // Tag por conversa: a mensagem nova substitui a notificação
            // anterior da mesma conversa (agrupa, estilo WhatsApp).
            tag: notification.tag,
            renotify: hasVisibleClient
              ? false
              : Boolean(notification.renotify),
            // Botão Responder: onde dá para digitar na notificação
            // (Android/ChromeOS) o texto vem no clique; no Chrome de
            // computador o clique abre a caixinha flutuante na aba.
            actions:
              conversationId && maxActions > 0
                ? [
                    {
                      action: 'reply',
                      type: 'text',
                      title: 'Responder',
                      placeholder: 'Digite sua resposta',
                    },
                    { action: 'open', title: 'Abrir conversa' },
                  ].slice(0, maxActions)
                : undefined,
            data: {
              url: notification.url || '/',
              accountId,
              conversationId,
              title: notification.title || '',
              body: notification.body || '',
            },
          }
        );
      })
  );
});

// Envia a resposta digitada na própria notificação (onde o navegador
// aceita texto nela). A autenticação da API vai nos cabeçalhos guardados
// no cookie cw_d_session_info; o service worker lê esse cookie pela
// Cookie Store API do Chromium. Se qualquer passo falhar, quem chamou
// abre a caixinha flutuante com o texto já preenchido — nada se perde.
const sendReplyFromNotification = async (data, content) => {
  const cookie = await self.cookieStore.get('cw_d_session_info');
  if (!cookie?.value) throw new Error('no_session_cookie');
  const auth = JSON.parse(decodeURIComponent(cookie.value));
  const response = await fetch(
    `/api/v1/accounts/${data.accountId}/conversations/${data.conversationId}/messages`,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'access-token': auth['access-token'],
        'token-type': auth['token-type'],
        client: auth.client,
        expiry: auth.expiry,
        uid: auth.uid,
      },
      body: JSON.stringify({ content, private: false }),
    }
  );
  if (!response.ok) throw new Error(`reply_failed_${response.status}`);
};

self.addEventListener('notificationclick', event => {
  let notification = event.notification;
  notification.close();

  const data = notification.data || {};
  const targetUrl = new URL(data.url || '/', self.location.origin).href;
  const replyText = (event.reply || '').trim();

  const focusOrOpen = url =>
    clients
      .matchAll({ type: 'window', includeUncontrolled: true })
      .then(windowClients => {
        // Reaproveita uma aba já aberta do app: foca e navega para a
        // conversa, em vez de abrir aba nova a cada clique.
        const appClient =
          windowClients.find(client => client.url === url) ||
          windowClients.find(client =>
            client.url.startsWith(`${self.location.origin}/app/`)
          ) ||
          windowClients.find(client =>
            client.url.startsWith(self.location.origin)
          );

        if (appClient) {
          return appClient.focus().then(focusedClient => {
            const client = focusedClient || appClient;
            if (client.url !== url && 'navigate' in client) {
              return client.navigate(url).catch(() => {
                if (clients.openWindow) return clients.openWindow(url);
                return undefined;
              });
            }
            return undefined;
          });
        }
        if (clients.openWindow) {
          return clients.openWindow(url);
        }
        return undefined;
      });

  // Responder: não sai da tela atual. Com aba aberta, foca a aba e pede
  // para ela abrir a caixinha flutuante por cima do que estiver aberto.
  // Sem aba, abre o app já com a caixinha por cima da primeira tela.
  const openQuickReply = draft =>
    clients
      .matchAll({ type: 'window', includeUncontrolled: true })
      .then(windowClients => {
        const appClient =
          windowClients.find(client =>
            client.url.startsWith(`${self.location.origin}/app/`)
          ) ||
          windowClients.find(client =>
            client.url.startsWith(self.location.origin)
          );
        if (appClient) {
          return appClient.focus().then(focusedClient => {
            (focusedClient || appClient).postMessage({
              type: 'notification-quick-reply',
              accountId: data.accountId,
              conversationId: data.conversationId,
              title: data.title,
              body: data.body,
              draft: draft || '',
            });
          });
        }
        const params = new URLSearchParams({
          quick_reply: String(data.conversationId),
          quick_reply_account: String(data.accountId || ''),
          quick_reply_title: data.title || '',
          quick_reply_body: data.body || '',
          quick_reply_draft: draft || '',
        });
        if (clients.openWindow) {
          return clients.openWindow(
            `${self.location.origin}/app?${params.toString()}`
          );
        }
        return undefined;
      });

  if (event.action === 'reply' && data.conversationId) {
    if (replyText) {
      event.waitUntil(
        sendReplyFromNotification(data, replyText).catch(error => {
          console.error('Reply from notification failed:', error);
          return openQuickReply(replyText);
        })
      );
    } else {
      event.waitUntil(openQuickReply(''));
    }
    return;
  }

  event.waitUntil(focusOrOpen(targetUrl));
});
