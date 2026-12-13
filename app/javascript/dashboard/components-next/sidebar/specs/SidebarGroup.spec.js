import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import SidebarGroup from '../SidebarGroup.vue';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { provideSidebarContext } from '../provider';

const push = vi.fn();

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(1),
}));

vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    shouldShow: () => true,
  }),
}));

vi.mock('vue-router', () => ({
  useRoute: () => ({ path: '/conversations', name: 'home', params: {} }),
  useRouter: () => ({
    push,
    resolve: to => ({ path: `/resolved/${to?.name || ''}` }),
    getRoutes: () => [],
  }),
}));

const children = [
  {
    name: 'Manage labels',
    label: 'Create and edit labels',
    to: { name: 'labels_list' },
    dividerAfter: true,
  },
  {
    name: 'Urgent-1',
    label: 'Urgent',
    badgeCount: 3,
    to: { name: 'label_conversations' },
  },
];

const mountGroup = (props = {}, context = {}) =>
  mount(
    {
      components: { SidebarGroup },
      setup() {
        provideSidebarContext({
          expandedItems: ref([]),
          setExpandedItem: vi.fn(),
          isCollapsed: ref(false),
          isResizing: ref(false),
          ...context,
        });
      },
      template: '<SidebarGroup v-bind="$attrs" />',
    },
    {
      attrs: {
        name: 'Labels',
        label: 'Labels',
        icon: 'i-lucide-tag',
        children,
        defaultCollapsed: true,
        expandOnly: true,
        persistKey: 'Conversation:Labels',
        ...props,
      },
      global: {
        stubs: {
          Policy: { template: '<li><slot /></li>' },
          Icon: { template: '<span class="icon" />' },
          SidebarGroupHeader: {
            props: {
              label: { type: String, default: '' },
              isExpanded: { type: Boolean, default: false },
            },
            emits: ['toggle'],
            template:
              '<button class="group-header" :aria-expanded="String(isExpanded)" @click="$emit(\'toggle\')">{{ label }}</button>',
          },
          SidebarGroupLeaf: {
            props: { label: { type: String, required: true } },
            template: '<li class="sidebar-leaf">{{ label }}</li>',
          },
          SidebarSubGroup: { template: '<li class="subgroup" />' },
          SidebarCollapsedPopover: {
            props: { label: { type: String, default: '' } },
            template: '<div class="collapsed-popover">{{ label }}</div>',
          },
        },
      },
    }
  );

describe('SidebarGroup (inboxes/labels)', () => {
  beforeEach(() => {
    push.mockClear();
    const store = {};
    Object.defineProperty(window, 'localStorage', {
      value: {
        getItem: key => store[key] || null,
        setItem: (key, value) => {
          store[key] = String(value);
        },
        removeItem: key => {
          delete store[key];
        },
        clear: () => {
          Object.keys(store).forEach(key => delete store[key]);
        },
      },
      configurable: true,
    });
    window.localStorage.clear();
  });

  it('starts as title only and expands on click without navigating', async () => {
    const wrapper = mountGroup();

    expect(wrapper.find('.group-header').attributes('aria-expanded')).toBe(
      'false'
    );
    expect(wrapper.find('.sidebar-leaf').isVisible()).toBe(false);

    await wrapper.find('.group-header').trigger('click');

    expect(wrapper.find('.group-header').attributes('aria-expanded')).toBe(
      'true'
    );
    expect(wrapper.findAll('.sidebar-leaf')[0].isVisible()).toBe(true);
    expect(push).not.toHaveBeenCalled();
    expect(
      JSON.parse(
        window.localStorage.getItem(
          LOCAL_STORAGE_KEYS.SIDEBAR_MINIMIZED_SECTIONS
        )
      )
    ).toEqual({ '1:Conversation:Labels': false });

    await wrapper.find('.group-header').trigger('click');

    expect(wrapper.find('.sidebar-leaf').isVisible()).toBe(false);
    expect(
      JSON.parse(
        window.localStorage.getItem(
          LOCAL_STORAGE_KEYS.SIDEBAR_MINIMIZED_SECTIONS
        )
      )
    ).toEqual({ '1:Conversation:Labels': true });
  });

  it('keeps the stored expanded choice from the old subgroup key', () => {
    window.localStorage.setItem(
      LOCAL_STORAGE_KEYS.SIDEBAR_MINIMIZED_SECTIONS,
      JSON.stringify({ '1:Conversation:Labels': false })
    );

    const wrapper = mountGroup();

    expect(wrapper.find('.group-header').attributes('aria-expanded')).toBe(
      'true'
    );
    expect(wrapper.find('.sidebar-leaf').isVisible()).toBe(true);
  });

  it('separates create/edit from the existing labels with a divider', async () => {
    const wrapper = mountGroup();
    await wrapper.find('.group-header').trigger('click');

    const divider = wrapper.find('li[aria-hidden="true"]');
    expect(divider.exists()).toBe(true);
    expect(divider.isVisible()).toBe(true);
  });

  it('collapsed: hover on the icon opens the flyout', async () => {
    const wrapper = mountGroup({}, { isCollapsed: ref(true) });

    expect(wrapper.find('.collapsed-popover').exists()).toBe(false);
    await wrapper.find('div.relative').trigger('mouseenter');

    expect(wrapper.find('.collapsed-popover').exists()).toBe(true);
    expect(wrapper.find('.collapsed-popover').text()).toBe('Labels');
  });

  it('collapsed: tap on the icon opens the flyout instead of navigating', async () => {
    const wrapper = mountGroup({}, { isCollapsed: ref(true) });

    await wrapper.find('button').trigger('click');

    expect(wrapper.find('.collapsed-popover').exists()).toBe(true);
    expect(push).not.toHaveBeenCalled();
  });
});
