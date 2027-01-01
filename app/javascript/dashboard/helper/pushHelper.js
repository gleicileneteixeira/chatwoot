/* eslint-disable no-console */
import NotificationSubscriptions from '../api/notificationSubscription';
import auth from '../api/auth';

// updateViaCache 'none': o navegador busca o sw.js novo sem passar pelo
// cache HTTP. Sem isso, um sw.js antigo em cache podia segurar a versão
// velha do service worker por horas e a janelinha nunca mudava.
const SERVICE_WORKER_OPTIONS = { updateViaCache: 'none' };

// Registro único por abertura da página. Antes, App, faixa de ativação,
// inscrição push e janelinha chamavam register() ao mesmo tempo; com
// updateViaCache 'none', cada chamada busca o sw.js e, na troca de
// versão, os registros simultâneos se abortavam ("Operation has been
// aborted") e a inscrição caía em "no active Service Worker". Quem
// chama junto agora espera o mesmo registro; a próxima abertura da
// página confere atualização de novo. Falha limpa o cache para a
// próxima tentativa poder registrar de verdade.
let registrationPromise = null;

export const registerServiceWorker = () => {
  if (!registrationPromise) {
    registrationPromise = navigator.serviceWorker
      .register('/sw.js', SERVICE_WORKER_OPTIONS)
      .catch(error => {
        registrationPromise = null;
        throw error;
      });
  }
  return registrationPromise;
};

// register() resolve com o registro, não com o worker ativo. O timeout
// repetindo no navegador dela era registro preso: worker esperando sem
// assumir (versão antiga sem skipWaiting) ou redundante depois de uma
// instalação que falhou — registration.active nunca aparecia, cada foco
// da janela tentava de novo e o console enchia de service_worker_timeout.
// Agora: espera acompanhando de verdade (polling + statechange), manda o
// worker esperando assumir (SKIP_WAITING), pede atualização se não há
// worker nenhum a caminho e, se mesmo assim não ativar, desregistra o
// registro preso e registra do zero uma vez.
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

const waitForActiveWorker = async (registration, timeoutMs = 8000) => {
  if (!registration || !('active' in registration)) return registration;
  const deadline = Date.now() + timeoutMs;
  let updateRequested = false;
  while (Date.now() < deadline) {
    if (registration.active) return registration;
    if (registration.waiting) {
      // Worker novo esperando o antigo sair: manda assumir já.
      registration.waiting.postMessage?.({ type: 'SKIP_WAITING' });
    } else if (!registration.installing && !updateRequested) {
      // Nenhum worker a caminho e nenhum ativo: registro preso.
      // Pedir atualização força o navegador a buscar o sw.js de novo.
      updateRequested = true;
      registration.update?.().catch(() => {});
    }
    // eslint-disable-next-line no-await-in-loop
    await sleep(200);
  }
  return registration.active ? registration : null;
};

let activeRegistrationPromise = null;

const ensureActiveRegistration = () => {
  if (!activeRegistrationPromise) {
    activeRegistrationPromise = (async () => {
      let registration = await waitForActiveWorker(
        await registerServiceWorker()
      );
      if (registration) return registration;
      // Registro preso de verdade: desregistra e registra do zero.
      const stuck = await registerServiceWorker().catch(() => null);
      await stuck?.unregister?.().catch(() => {});
      registrationPromise = null;
      registration = await waitForActiveWorker(
        await registerServiceWorker()
      );
      if (!registration) throw new Error('service_worker_timeout');
      return registration;
    })().finally(() => {
      activeRegistrationPromise = null;
    });
  }
  return activeRegistrationPromise;
};

// Falha recente não vira loop: quem chama de novo em seguida (foco da
// janela, mensagem nova) recebe o mesmo erro sem tentar nem logar outra
// vez. Tentativa manual (botão Ativar/Testar) força com { force: true }.
const FAILURE_COOLDOWN_MS = 60 * 1000;
let lastPushFailure = null; // { error, at }

const recentPushFailure = () =>
  lastPushFailure && Date.now() - lastPushFailure.at < FAILURE_COOLDOWN_MS
    ? lastPushFailure.error
    : null;

const notePushFailure = error => {
  const first = !recentPushFailure();
  lastPushFailure = { error, at: Date.now() };
  if (first) console.warn('Push indisponível neste navegador:', error);
};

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
const doSubscribeToPush = async () => {
  const vapidPublicKey = window.chatwootConfig.vapidPublicKey;
  // Garante o service worker registrado E ativo antes de assinar: sem
  // registro nada acontece, e no meio da troca de versão o registro
  // existe mas ainda não tem worker ativo.
  const registration = await ensureActiveRegistration();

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
    if (error?.name === 'AbortError') {
      // Troca de versão bem na hora de assinar: espera o worker novo
      // ativar e tenta uma vez mais, em vez de falhar a ativação.
      await ensureActiveRegistration();
      return registration.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: vapidPublicKey,
      });
    }
    if (error?.name !== 'InvalidStateError') throw error;
    const stale = await registration.pushManager.getSubscription();
    await stale?.unsubscribe();
    return registration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: vapidPublicKey,
    });
  }
};

// Inscrição única em andamento: App e faixa de ativação pedem ao mesmo
// tempo na abertura, e duas assinaturas simultâneas se atrapalham.
let subscriptionPromise = null;

const subscribeToPush = () => {
  if (!subscriptionPromise) {
    subscriptionPromise = doSubscribeToPush().finally(() => {
      subscriptionPromise = null;
    });
  }
  return subscriptionPromise;
};

export const registerSubscription = (
  onSuccess = () => {},
  onError = () => {},
  { force = false } = {}
) => {
  if (!window.chatwootConfig.vapidPublicKey) {
    onError(new Error('missing_vapid_key'));
    return;
  }
  const recent = !force && recentPushFailure();
  if (recent) {
    onError(recent);
    return;
  }
  subscribeToPush()
    .then(sendRegistrationToServer)
    .then(() => {
      lastPushFailure = null;
      onSuccess();
    })
    .catch(error => {
      notePushFailure(error);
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
  const recent = recentPushFailure();
  if (recent) throw recent;
  try {
    return await ensureActiveRegistration();
  } catch (error) {
    notePushFailure(error);
    throw error;
  }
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
  // ensureActiveRegistration já espera ativar e recupera registro preso;
  // falhar aqui cai na reserva direta sem repetir tentativa nem erro no
  // console a cada mensagem.
  const registration = await readyRegistration();
  await registration.showNotification(title, options);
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
            accountId: options.data.accountId,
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
    icon: '/favicon-512x512.png?v=atto43',
    badge: '/favicon-96x96.png?v=atto43',
    tag: 'chatwoot-test-notification',
    renotify: true,
    data: { url: window.location.pathname },
  };
  try {
    await showViaServiceWorker(title, options);
  } catch {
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
  // Vale para qualquer tipo de aviso (atribuição, criação, menção):
  // se a mensagem do aviso não é recebida, não sobe pop-up.
  if (
    notification.secondary_actor &&
    'message_type' in notification.secondary_actor &&
    notification.secondary_actor.message_type !== 0
  ) {
    return false;
  }
  if (getNotificationPermission() !== 'granted') return false;
  if (window.chatwootConfig?.isNativeApp) return false;

  const conversation = notification.primary_actor || {};
  const accountId = notification.account_id;
  const isSystem = Boolean(notification.meta?.system);
  const conversationId = isSystem ? null : conversation.id;
  const url = isSystem
    ? notification.meta.url || '/app'
    : accountId && conversationId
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
    conversation.group_title ||
    conversation.meta?.sender?.name ||
    notification.push_message_title ||
    'Nova mensagem';
  const body =
    notification.browser_push_body || notification.push_message_body || '';
  const options = {
    body,
    icon: '/favicon-512x512.png?v=atto43',
    badge: '/favicon-96x96.png?v=atto43',
    tag: isSystem
      ? `system_${notification.meta.dedupe_key || notification.id}`
      : accountId && conversationId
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
  } catch {
    showDirectNotification(title, options);
  }
  return true;
};

export const requestPushPermissions = ({
  onSuccess,
  onError = () => {},
  force = false,
}) => {
  if (!window.isSecureContext) {
    // Sem HTTPS o navegador nem oferece notificação: motivo certo, em vez
    // de dizer que o navegador não suporta.
    onError(new Error('insecure_context'));
  } else if (!('Notification' in window)) {
    // eslint-disable-next-line no-console
    console.warn('Notification is not supported');
    onError(new Error('unsupported'));
  } else if (Notification.permission === 'granted') {
    registerSubscription(onSuccess, onError, { force });
  } else if (Notification.permission === 'denied') {
    // Bloqueado no navegador: avisar em vez de falhar em silêncio.
    onError(new Error('denied'));
  } else {
    Notification.requestPermission(permission => {
      if (permission === 'granted') {
        registerSubscription(onSuccess, onError, { force });
      } else {
        onError(new Error(permission));
      }
    });
  }
};
