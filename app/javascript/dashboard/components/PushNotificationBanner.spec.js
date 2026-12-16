import { flushPromises, mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import PushNotificationBanner from './PushNotificationBanner.vue';
import { requestPushPermissions } from 'dashboard/helper/pushHelper';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

vi.mock('dashboard/helper/pushHelper', () => ({
  requestPushPermissions: vi.fn(({ onSuccess }) => onSuccess()),
  registerServiceWorker: vi.fn(async () => ({
    pushManager: {
      getSubscription: vi.fn().mockResolvedValue({ endpoint: 'https://push.example/1' }),
    },
  })),
}));

const mountComponent = () =>
  mount(PushNotificationBanner, {
    props: { accountId: 16 },
    global: {
      mocks: { $t: key => key },
    },
  });

describe('PushNotificationBanner', () => {
  beforeEach(() => {
    window.localStorage.clear();
    window.sessionStorage.clear();
    Object.defineProperty(window, 'chatwootConfig', {
      configurable: true,
      value: { vapidPublicKey: 'test-key' },
    });
    Object.defineProperty(window, 'PushManager', {
      configurable: true,
      value: class PushManager {},
    });
    Object.defineProperty(window, 'Notification', {
      configurable: true,
      value: {
        permission: 'default',
        requestPermission: vi.fn(async () => {
          window.Notification.permission = 'granted';
          return 'granted';
        }),
      },
    });
    Object.defineProperty(navigator, 'serviceWorker', {
      configurable: true,
      value: {
        ready: Promise.resolve({
          pushManager: {
            getSubscription: vi.fn().mockResolvedValue(null),
          },
        }),
      },
    });
  });

  afterEach(() => {
    delete window.PushManager;
    delete window.Notification;
    delete window.chatwootConfig;
    vi.clearAllMocks();
  });

  it('shows the warning while browser notifications are not granted', async () => {
    const wrapper = mountComponent();
    await nextTick();
    await flushPromises();

    expect(wrapper.text()).toContain('CHAT_LIST.PUSH_NOTIFICATIONS.DISABLED');
    // Flutuante e compacto perto do chat, fora do fluxo: não ocupa a
    // largura toda nem empurra a conversa.
    const banner = wrapper.get('[role="status"]');
    expect(banner.classes()).toContain('fixed');
    expect(banner.classes()).toContain('max-w-md');
    expect(banner.classes()).not.toContain('mx-2');
  });

  it('dismisses the warning and keeps it dismissed across browser sessions', async () => {
    const wrapper = mountComponent();
    await nextTick();
    await flushPromises();

    await wrapper
      .get('[aria-label="CHAT_LIST.PUSH_NOTIFICATIONS.CLOSE"]')
      .trigger('click');

    expect(wrapper.find('[role="status"]').exists()).toBe(false);
    expect(
      Number(window.localStorage.getItem('push-notification-banner-dismissed-16'))
    ).toBeGreaterThan(0);
  });

  it('requests permission and registers browser push when activated', async () => {
    const wrapper = mountComponent();
    await nextTick();
    await flushPromises();

    await wrapper
      .findAll('button')
      .find(button =>
        button.text().includes('CHAT_LIST.PUSH_NOTIFICATIONS.ACTIVATE')
      )
      .trigger('click');
    await vi.waitFor(() => expect(requestPushPermissions).toHaveBeenCalled());

    expect(Notification.requestPermission).toHaveBeenCalled();
    expect(wrapper.find('[role="status"]').exists()).toBe(false);
  });
  it('mostra o aviso de novo se a ativação silenciosa falhar', async () => {
    window.Notification.permission = 'granted';
    requestPushPermissions.mockImplementationOnce(({ onError }) =>
      onError(new Error('subscribe failed'))
    );
    const wrapper = mountComponent();
    await nextTick();
    await flushPromises();

    expect(wrapper.find('[role="status"]').exists()).toBe(true);
    expect(wrapper.text()).toContain('CHAT_LIST.PUSH_NOTIFICATIONS.FAILED');
  });

  it('falha de ativação aparece mesmo com o aviso adiado', async () => {
    window.Notification.permission = 'granted';
    window.localStorage.setItem(
      'push-notification-banner-dismissed-16',
      String(Date.now())
    );
    requestPushPermissions.mockImplementationOnce(({ onError }) =>
      onError(new Error('subscribe failed'))
    );
    const wrapper = mountComponent();
    await nextTick();
    await flushPromises();

    expect(wrapper.find('[role="status"]').exists()).toBe(true);
    expect(wrapper.text()).toContain('CHAT_LIST.PUSH_NOTIFICATIONS.FAILED');
  });

  it('não mostra o aviso para quem já concedeu a permissão', async () => {
    window.Notification.permission = 'granted';
    const wrapper = mountComponent();
    await nextTick();
    await flushPromises();

    expect(wrapper.find('[role="status"]').exists()).toBe(false);
  });
});
