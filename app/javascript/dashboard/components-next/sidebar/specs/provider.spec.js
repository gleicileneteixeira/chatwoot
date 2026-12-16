import { useSidebarResize } from '../provider';

const mocks = vi.hoisted(() => ({
  uiSettings: { value: {} },
  updateUISettings: vi.fn(),
}));

vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => mocks,
}));

describe('useSidebarResize', () => {
  beforeEach(() => {
    mocks.uiSettings.value = {};
    mocks.updateUISettings.mockClear();
  });

  it('starts expanded when no width preference exists', () => {
    const { sidebarWidth, isCollapsed } = useSidebarResize();

    expect(sidebarWidth.value).toBe(200);
    expect(isCollapsed.value).toBe(false);
  });

  it('keeps an explicitly saved width preference', () => {
    mocks.uiSettings.value = { sidebar_width: 240 };

    const { sidebarWidth, isCollapsed } = useSidebarResize();

    expect(sidebarWidth.value).toBe(240);
    expect(isCollapsed.value).toBe(false);
  });

  it('expands to the standard desktop width', () => {
    const { sidebarWidth, snapToExpanded } = useSidebarResize();

    snapToExpanded();

    expect(sidebarWidth.value).toBe(200);
    expect(mocks.updateUISettings).toHaveBeenCalledWith({
      sidebar_width: 200,
      sidebar_mode: 'expanded',
    });
  });

  it('persists the collapsed width and restores it on the next load', () => {
    mocks.uiSettings.value = { sidebar_width: 240 };
    const { snapToCollapsed } = useSidebarResize();

    snapToCollapsed();

    expect(mocks.updateUISettings).toHaveBeenCalledWith({
      sidebar_width: 56,
      sidebar_mode: 'collapsed',
    });

    mocks.uiSettings.value = { sidebar_width: 56 };
    const restoredSidebar = useSidebarResize();

    expect(restoredSidebar.sidebarWidth.value).toBe(56);
    expect(restoredSidebar.isCollapsed.value).toBe(true);
  });
  it('rests as a dot and restores that mode on the next load', () => {
    const { sidebarMode, snapToDot } = useSidebarResize();

    snapToDot();

    expect(sidebarMode.value).toBe('dot');
    expect(mocks.updateUISettings).toHaveBeenCalledWith({
      sidebar_width: 56,
      sidebar_mode: 'dot',
    });

    mocks.uiSettings.value = { sidebar_width: 56, sidebar_mode: 'dot' };
    expect(useSidebarResize().sidebarMode.value).toBe('dot');
  });

  it('derives the mode from the saved width when no mode exists', () => {
    mocks.uiSettings.value = { sidebar_width: 56 };
    expect(useSidebarResize().sidebarMode.value).toBe('collapsed');

    mocks.uiSettings.value = { sidebar_width: 240 };
    expect(useSidebarResize().sidebarMode.value).toBe('expanded');
  });
  it('defaults to the fully hidden sidebar preference', () => {
    expect(useSidebarResize().sidebarTotallyHidden.value).toBe(true);
  });

  it('never rests as a dot when the preference is off', () => {
    mocks.uiSettings.value = { sidebar_totally_hidden: false };
    const { sidebarMode, sidebarTotallyHidden, snapToDot } =
      useSidebarResize();

    expect(sidebarTotallyHidden.value).toBe(false);
    snapToDot();
    expect(sidebarMode.value).toBe('collapsed');
    expect(mocks.updateUISettings).toHaveBeenCalledWith({
      sidebar_width: 56,
      sidebar_mode: 'collapsed',
    });
  });

  it('restores collapsed instead of the dot when the preference is off', () => {
    mocks.uiSettings.value = {
      sidebar_width: 56,
      sidebar_mode: 'dot',
      sidebar_totally_hidden: false,
    };
    expect(useSidebarResize().sidebarMode.value).toBe('collapsed');
  });
});
