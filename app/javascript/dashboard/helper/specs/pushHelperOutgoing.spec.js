import { showLocalNotification } from '../pushHelper';

vi.mock('../../api/notificationSubscription', () => ({
  default: { create: vi.fn(), testPush: vi.fn() },
}));

vi.mock('../../api/auth', () => ({
  default: { hasAuthCookie: () => false },
}));

const base = {
  id: 1,
  account_id: 1,
  push_enabled: true,
  browser_push_title: 'Contato',
  browser_push_body: 'Oi',
  primary_actor: { id: 42 },
};

describe('pop-up só de mensagem recebida', () => {
  it('não mostra pop-up de mensagem de saída, em qualquer tipo de aviso', async () => {
    window.Notification = { permission: 'granted', maxActions: 2 };
    for (const notification_type of [
      'assigned_conversation_new_message',
      'participating_conversation_new_message',
      'conversation_assignment',
      'conversation_creation',
      'conversation_mention',
    ]) {
      await expect(
        showLocalNotification({
          ...base,
          notification_type,
          secondary_actor: { message_type: 1 },
        })
      ).resolves.toBe(false);
    }
  });

  it('mostra pop-up de mensagem recebida', async () => {
    window.Notification = { permission: 'granted', maxActions: 2 };
    const showNotification = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(window.navigator, 'serviceWorker', {
      configurable: true,
      value: {
        register: vi.fn().mockResolvedValue({ active: {}, showNotification }),
      },
    });
    await expect(
      showLocalNotification({
        ...base,
        notification_type: 'assigned_conversation_new_message',
        secondary_actor: { message_type: 0 },
      })
    ).resolves.toBe(true);
    expect(showNotification).toHaveBeenCalledTimes(1);
  });
});
