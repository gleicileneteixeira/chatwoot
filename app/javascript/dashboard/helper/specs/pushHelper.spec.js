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

  it('retries via service worker before the buttonless fallback', async () => {
    window.Notification = { permission: 'granted', maxActions: 2 };
    const showNotification = vi
      .fn()
      .mockRejectedValueOnce(new Error('installing'))
      .mockResolvedValueOnce(undefined);
    Object.defineProperty(window.navigator, 'serviceWorker', {
      configurable: true,
      value: {
        register: vi.fn().mockResolvedValue({}),
        ready: Promise.resolve({ showNotification }),
      },
    });

    await expect(showLocalNotification(notification)).resolves.toBe(true);
    expect(showNotification).toHaveBeenCalledTimes(2);
    expect(
      showNotification.mock.calls[1][1].actions.map(action => action.action)
    ).toEqual(['reply', 'open']);
  });
});
