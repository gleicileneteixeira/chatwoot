/* eslint-disable no-console */
import NotificationSubscriptions from '../api/notificationSubscription';
import auth from '../api/auth';

// updateViaCache 'none': o navegador busca o sw.js novo sem passar pelo
// cache HTTP. Sem isso, um sw.js antigo em cache podia segurar a versão
// velha do service worker por horas e a janelinha nunca mudava.
const SERVICE_WORKER_OPTIONS = { updateViaCache: 'none' };

export const registerServiceWorker = () =>
  navigator.serviceWorker.register('/sw.js', SERVICE_WORKER_OPTIONS);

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

  registerServiceWorker()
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
  await registerServiceWorker();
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

// serviceWorker.ready nunca resolve se o service worker não estiver
// registrado/ativo: sem prazo, o botão de testar ficava mudo para sempre.
// Registra antes e desiste com erro nomeado depois de 5 segundos.
const readyRegistration = async () => {
  await registerServiceWorker();
  return Promise.race([
    navigator.serviceWorker.ready,
    new Promise((_, reject) => {
      setTimeout(() => reject(new Error('service_worker_timeout')), 5000);
    }),
  ]);
};

// Botões da janelinha (Responder + Abrir conversa), iguais nos dois
// caminhos: aba aberta (aqui) e push do servidor (sw.js). Antes, cada
// caminho montava a lista por conta e a reserva direta mostrava sem
// botão nenhum — por isso o Responder aparecia umas vezes e outras não.
// maxActions indefinido (navegador que não expõe a contagem) não pode
// derrubar os botões: assume 2 e o navegador corta o que não couber.
// Só maxActions 0 de verdade (sem suporte a botões) fica sem ações.
export const notificationActions = () => {
  const maxActions = Notification.maxActions;
  if (maxActions === 0) return undefined;
  return [
    {
      action: 'reply',
      type: 'text',
      title: 'Responder',
      placeholder: 'Digite sua resposta',
    },
    { action: 'open', title: 'Abrir conversa' },
  ].slice(0, maxActions || 2);
};

const showViaServiceWorker = async (title, options) => {
  try {
    const registration = await readyRegistration();
    await registration.showNotification(title, options);
  } catch (error) {
    // Uma segunda tentativa antes de desistir do service worker: na
    // primeira chamada ele pode ainda estar instalando/atualizando, e
    // cair direto na reserva sem botões fazia o Responder sumir.
    console.error('Notification via service worker failed, retrying:', error);
    const registration = await readyRegistration();
    await registration.showNotification(title, options);
  }
};

// Reserva direta pela Notification API, para quando o service worker não
// responde. No Chrome de computador funciona com a permissão concedida;
// onde o construtor é proibido (Android), lança e quem chamou mostra o erro.
const showDirectNotification = (title, options) => {
  // O construtor direto não aceita botões de ação (lança erro): aqui vai
  // sem ações, e o clique abre a conversa como antes.
  const { actions, ...directOptions } = options;
  const notification = new Notification(title, directOptions);
  notification.onclick = () => {
    window.focus();
    if (options.data?.conversationId) {
      // Sem botão nesta reserva, o clique faz o papel do Responder:
      // abre a caixinha flutuante por cima da tela atual, igual ao
      // caminho do service worker, em vez de só navegar.
      window.dispatchEvent(
        new CustomEvent('notification-quick-reply', {
          detail: {
            conversationId: options.data.conversationId,
            title: options.data.title || title,
            body: options.data.body || options.body || '',
            draft: '',
          },
        })
      );
    } else if (options.data?.url) {
      window.location.assign(options.data.url);
    }
    notification.close();
  };
};

// Notificação de teste disparada pelo próprio navegador (service worker):
// prova na hora se a janelinha do Chrome sobe, sem depender de mensagem nova.
// Falha lança erro nomeado para a tela mostrar o motivo em português, em vez
// de não acontecer nada.
export const showTestNotification = async (title, body) => {
  const permission = getNotificationPermission();
  if (permission !== 'granted') {
    throw new Error(permission === 'denied' ? 'denied' : 'not_granted');
  }
  const options = {
    body,
    icon: '/favicon-512x512.png',
    badge: '/favicon-96x96.png',
    tag: 'chatwoot-test-notification',
    renotify: true,
    data: { url: window.location.pathname },
  };
  try {
    await showViaServiceWorker(title, options);
  } catch (error) {
    console.error('Test notification via service worker failed:', error);
    showDirectNotification(title, options);
  }
  return true;
};

// Teste de ponta a ponta: garante a inscrição deste navegador salva no
// servidor e pede para o servidor mandar um push de verdade para ela.
// Se voltar sucesso, VAPID + inscrição + entrega estão provados; se falhar,
// o erro do servidor volta para a tela mostrar em português.
export const requestServerPushTest = async (title, body) => {
  if (!window.chatwootConfig.vapidPublicKey) {
    throw new Error('missing_vapid_key');
  }
  const subscription = await subscribeToPush();
  await sendRegistrationToServer(subscription);
  const response = await NotificationSubscriptions.testPush({
    endpoint: subscription.endpoint,
    title,
    body,
  });
  return response.data;
};

// Janelinha com a aba aberta: quando a notificação chega pelo tempo real
// (ActionCable), mostra direto neste navegador, sem depender da entrega do
// push pelo servidor do Google. O push do servidor continua valendo para
// aba fechada; quando os dois chegam, a mesma tag faz um substituir o outro
// sem alertar duas vezes. Só não mostra se a pessoa já está olhando aquela
// conversa com a aba focada — aí o aviso seria ruído.
export const showLocalNotification = async notification => {
  if (!notification || notification.push_enabled === false) return false;
  // Janelinha só de mensagem recebida (message_type 0): saída pelo chat,
  // celular ou automação nunca sobe aviso. O servidor já barra na origem;
  // aqui é a trava para notificação criada por outro caminho.
  const isNewMessageNotification = [
    'assigned_conversation_new_message',
    'participating_conversation_new_message',
  ].includes(notification.notification_type);
  if (
    isNewMessageNotification &&
    notification.secondary_actor &&
    notification.secondary_actor.message_type !== 0
  ) {
    return false;
  }
  if (getNotificationPermission() !== 'granted') return false;
  if (window.chatwootConfig?.isNativeApp) return false;

  const conversation = notification.primary_actor || {};
  const accountId = notification.account_id;
  const conversationId = conversation.id;
  const url =
    accountId && conversationId
      ? `/app/accounts/${accountId}/conversations/${conversationId}`
      : '/app';

  const lookingAtConversation =
    document.visibilityState === 'visible' &&
    document.hasFocus() &&
    conversationId &&
    window.location.pathname.endsWith(`/conversations/${conversationId}`);
  if (lookingAtConversation) return false;

  const title =
    notification.browser_push_title ||
    conversation.meta?.sender?.name ||
    conversation.group_title ||
    notification.push_message_title ||
    'Nova mensagem';
  const body =
    notification.browser_push_body || notification.push_message_body || '';
  const options = {
    body,
    icon: '/favicon-512x512.png',
    badge: '/favicon-96x96.png',
    tag:
      accountId && conversationId
        ? `conversation_${accountId}_${conversationId}`
        : `notification_${notification.id}`,
    // Renotify para cada mensagem nova alertar de novo na mesma conversa.
    // O push do servidor, ao chegar com aba visível, substitui esta sem
    // renotify (ver sw.js), então não toca duas vezes pela mesma mensagem.
    renotify: true,
    // Botão Responder na janelinha: onde o navegador aceita digitar na
    // própria notificação (Android/ChromeOS), o texto vem no clique;
    // onde não aceita (Chrome de computador), o clique abre a caixinha
    // flutuante de resposta rápida por cima da tela atual (ver sw.js).
    actions:
      accountId && conversationId ? notificationActions() : undefined,
    data: { url, accountId, conversationId, title, body },
  };

  try {
    await showViaServiceWorker(title, options);
  } catch (error) {
    console.error('Local notification via service worker failed:', error);
    showDirectNotification(title, options);
  }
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
