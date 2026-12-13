import { mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import NetworkNotification from '../NetworkNotification.vue';
import { BUS_EVENTS } from 'shared/constants/busEvents';

const handlers = {};

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('vue-router', () => ({
  useRoute: () => ({ name: 'home' }),
}));

vi.mock('dashboard/composables/emitter', () => ({
  useEmitter: (eventName, callback) => {
    handlers[eventName] = callback;
  },
}));

vi.mock('dashboard/helper/routeHelpers', () => ({
  isAConversationRoute: () => true,
  isAInboxViewRoute: () => false,
  isNotificationRoute: () => false,
}));

const mountBanner = () =>
  mount(NetworkNotification, {
    global: {
      mocks: { $t: key => key },
      stubs: {
        Button: {
          props: ['icon', 'title'],
          template: '<button :title="title" />',
        },
        'fluent-icon': true,
      },
    },
  });

const banner = wrapper => wrapper.find('.fixed');
const emit = eventName => handlers[eventName]();

describe('NetworkNotification', () => {
  let wrapper;

  beforeEach(() => {
    vi.useFakeTimers();
    Object.keys(handlers).forEach(key => delete handlers[key]);
    wrapper = mountBanner();
  });

  afterEach(() => {
    wrapper?.unmount();
    vi.useRealTimers();
  });

  it('não mostra nada numa queda rápida do websocket', async () => {
    emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
    await vi.advanceTimersByTimeAsync(30 * 1000);
    await nextTick();
    expect(banner(wrapper).isVisible()).toBe(false);

    emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
    emit(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED);
    await vi.advanceTimersByTimeAsync(5 * 60 * 1000);
    await nextTick();
    // Nem o aviso de queda, nem o "conectado" piscam.
    expect(banner(wrapper).isVisible()).toBe(false);
  });

  it('mostra a faixa com Atualizar só após 2 minutos desconectado', async () => {
    emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
    await vi.advanceTimersByTimeAsync(2 * 60 * 1000 - 1000);
    await nextTick();
    expect(banner(wrapper).isVisible()).toBe(false);

    await vi.advanceTimersByTimeAsync(1000);
    await nextTick();
    expect(banner(wrapper).isVisible()).toBe(true);
    expect(wrapper.text()).toContain('NETWORK.NOTIFICATION.OFFLINE');
    expect(wrapper.find('[title="NETWORK.BUTTON.REFRESH"]').exists()).toBe(
      true
    );
  });

  it('eventos repetidos da mesma queda não reiniciam a contagem', async () => {
    emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
    await vi.advanceTimersByTimeAsync(90 * 1000);
    emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
    await vi.advanceTimersByTimeAsync(30 * 1000);
    await nextTick();
    expect(banner(wrapper).isVisible()).toBe(true);
  });

  it('some na hora ao reconectar e zera a contagem para a próxima queda', async () => {
    emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
    await vi.advanceTimersByTimeAsync(2 * 60 * 1000);
    await nextTick();
    expect(banner(wrapper).isVisible()).toBe(true);

    emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
    await nextTick();
    expect(wrapper.text()).toContain('NETWORK.NOTIFICATION.RECONNECTING');

    emit(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED);
    await nextTick();
    expect(wrapper.text()).toContain(
      'NETWORK.NOTIFICATION.RECONNECT_SUCCESS'
    );

    await vi.advanceTimersByTimeAsync(2000);
    await nextTick();
    expect(banner(wrapper).isVisible()).toBe(false);

    // Nova queda rápida continua sem mostrar nada.
    emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
    await vi.advanceTimersByTimeAsync(60 * 1000);
    emit(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED);
    await vi.advanceTimersByTimeAsync(5 * 60 * 1000);
    await nextTick();
    expect(banner(wrapper).isVisible()).toBe(false);
  });

  it('fechar durante a queda silencia até a próxima desconexão', async () => {
    emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
    await vi.advanceTimersByTimeAsync(2 * 60 * 1000);
    await nextTick();
    expect(banner(wrapper).isVisible()).toBe(true);

    const buttons = wrapper.findAll('button');
    await buttons[buttons.length - 1].trigger('click');
    await vi.advanceTimersByTimeAsync(5 * 60 * 1000);
    await nextTick();
    expect(banner(wrapper).isVisible()).toBe(false);
  });
});
