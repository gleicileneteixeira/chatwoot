import { notificationActions, showLocalNotification } from '../pushHelper';

vi.mock('../../api/notificationSubscription', () => ({
  default: { create: vi.fn(), testPush: vi.fn() },
}));

vi.mock('../../api/auth', () => ({
  default: { hasAuthCookie: () => false },
}));

const notification = {
  id: 1,
  account_id: 1,
  notification_type: 'assigned_conversation_new_message',
  push_enabled: true,
  browser_push_title: 'Contato',
  browser_push_body: 'Oi',
  primary_actor: { id: 42 },
  secondary_actor: { message_type: 0 },
};

describe('pushHelper notification actions', () => {
  const originalNotification = window.Notification;

  afterEach(() => {
    window.Notification = originalNotification;
    vi.restoreAllMocks();
  });

  it('keeps Responder when maxActions is undefined', () => {
    window.Notification = { permission: 'granted' };
    expect(notificationActions().map(action => action.action)).toEqual([
      'reply',
      'open',
    ]);
  });

  it('omits actions only when maxActions is really 0', () => {
    window.Notification = { permission: 'granted', maxActions: 0 };
    expect(notificationActions()).toBeUndefined();
  });

  it('shows via service worker with Responder action', async () => {
    window.Notification = { permission: 'granted', maxActions: 2 };
    const showNotification = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(window.navigator, 'serviceWorker', {
      configurable: true,
      value: {
        register: vi.fn().mockResolvedValue({ active: {}, showNotification }),
      },
    });

    await expect(showLocalNotification(notification)).resolves.toBe(true);
    expect(showNotification).toHaveBeenCalledTimes(1);
    expect(
      showNotification.mock.calls[0][1].actions.map(action => action.action)
    ).toEqual(['reply', 'open']);
  });

  it('uses the group name as local popup title, keeping the sender in the body', async () => {
    window.Notification = { permission: 'granted', maxActions: 2 };
    const showNotification = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(window.navigator, 'serviceWorker', {
      configurable: true,
      value: {
        register: vi.fn().mockResolvedValue({ active: {}, showNotification }),
      },
    });

    await showLocalNotification({
      ...notification,
      browser_push_title: null,
      browser_push_body: 'Pessoa: Oi',
      primary_actor: {
        id: 42,
        group: true,
        group_title: 'Grupo Comercial',
        meta: { sender: { name: 'Pessoa' } },
      },
    });
    expect(showNotification.mock.calls[0][0]).toBe('Grupo Comercial');
    expect(showNotification.mock.calls[0][1].body).toBe('Pessoa: Oi');
  });

  it('does not retry push registration in a loop after failure', async () => {
    vi.resetModules();
    window.chatwootConfig = { vapidPublicKey: new Uint8Array([1, 2, 3]) };
    const register = vi.fn().mockRejectedValue(new Error('boom'));
    Object.defineProperty(window.navigator, 'serviceWorker', {
      configurable: true,
      value: { register },
    });
    const { registerSubscription } = await import('../pushHelper');
    const attempt = () =>
      new Promise(resolve =>
        registerSubscription(
          () => resolve('ok'),
          error => resolve(error.message)
        )
      );

    await expect(attempt()).resolves.toBe('boom');
    await expect(attempt()).resolves.toBe('boom');
    expect(register).toHaveBeenCalledTimes(1);
  });

  it('shares one registration between concurrent callers', async () => {
    vi.resetModules();
    const register = vi.fn().mockResolvedValue({ active: {} });
    Object.defineProperty(window.navigator, 'serviceWorker', {
      configurable: true,
      value: { register },
    });
    const { registerServiceWorker } = await import('../pushHelper');

    await Promise.all([
      registerServiceWorker(),
      registerServiceWorker(),
      registerServiceWorker(),
    ]);
    expect(register).toHaveBeenCalledTimes(1);
  });

  it('waits for the worker to activate before subscribing', async () => {
    vi.resetModules();
    window.chatwootConfig = { vapidPublicKey: new Uint8Array([1, 2, 3]) };
    const listeners = {};
    const installing = {
      state: 'installing',
      addEventListener: (event, callback) => {
        listeners[event] = callback;
      },
    };
    const registration = {
      active: null,
      installing,
      waiting: null,
      addEventListener: vi.fn(),
      pushManager: {
        getSubscription: vi.fn().mockResolvedValue(null),
        subscribe: vi.fn(async () => {
          if (!registration.active) {
            const error = new Error('no active Service Worker');
            error.name = 'AbortError';
            throw error;
          }
          return { endpoint: 'https://push.example/1' };
        }),
      },
    };
    Object.defineProperty(window.navigator, 'serviceWorker', {
      configurable: true,
      value: { register: vi.fn().mockResolvedValue(registration) },
    });
    const { registerSubscription } = await import('../pushHelper');

    const result = new Promise((resolve, reject) =>
      registerSubscription(resolve, reject)
    );
    await vi.waitFor(() => expect(listeners.statechange).toBeDefined());
    registration.active = installing;
    installing.state = 'activated';
    listeners.statechange();

    await expect(result).resolves.toBeUndefined();
    expect(registration.pushManager.subscribe).toHaveBeenCalledTimes(1);
  });
});
