import { inject, provide, ref, computed, watch } from 'vue';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useRouter } from 'vue-router';
import { useUISettings } from 'dashboard/composables/useUISettings';

const SidebarControl = Symbol('SidebarControl');

const MIN_WIDTH = 56;
const EXPANDED_WIDTH = 200;
// Sidebar starts expanded so inboxes, labels and their counts are visible
// and clickable right away; collapsing is an explicit user choice.
const DEFAULT_WIDTH = EXPANDED_WIDTH;
const COLLAPSED_THRESHOLD = 160;
const MAX_WIDTH = 320;

// Shared state for active popover (only one can be open at a time)
const activePopover = ref(null);
let globalCloseTimeout = null;

export function useSidebarResize() {
  const { uiSettings, updateUISettings } = useUISettings();

  const sidebarWidth = ref(uiSettings.value.sidebar_width ?? DEFAULT_WIDTH);
  const isCollapsed = computed(() => sidebarWidth.value < COLLAPSED_THRESHOLD);

  // Três níveis no computador: bolinha em repouso ('dot'), recolhida
  // fixa só com ícones ('collapsed') e expandida com nomes
  // ('expanded'). Sem modo salvo, vale o comportamento de sempre,
  // derivado da largura guardada.
  const savedMode = uiSettings.value.sidebar_mode;
  // Preferência por usuário: menu lateral totalmente oculto (só a
  // bolinha). Sem escolha salva, vale ligado, igual ao comportamento
  // atual; desligado, o recolhido fica fixo visível e nunca vira bolinha.
  const sidebarTotallyHidden = computed(
    () => uiSettings.value.sidebar_totally_hidden ?? true
  );
  const sidebarMode = ref(
    ['dot', 'collapsed', 'expanded'].includes(savedMode)
      ? savedMode === 'dot' && !sidebarTotallyHidden.value
        ? 'collapsed'
        : savedMode
      : isCollapsed.value
        ? 'collapsed'
        : 'expanded'
  );


  const setSidebarWidth = width => {
    sidebarWidth.value = Math.max(MIN_WIDTH, Math.min(MAX_WIDTH, width));
  };

  const saveWidth = () => {
    sidebarMode.value = 'expanded';
    updateUISettings({
      sidebar_width: sidebarWidth.value,
      sidebar_mode: 'expanded',
    });
  };

  const snapToCollapsed = () => {
    sidebarWidth.value = MIN_WIDTH;
    sidebarMode.value = 'collapsed';
    updateUISettings({ sidebar_width: MIN_WIDTH, sidebar_mode: 'collapsed' });
  };

  const snapToExpanded = () => {
    sidebarWidth.value = EXPANDED_WIDTH;
    sidebarMode.value = 'expanded';
    updateUISettings({
      sidebar_width: EXPANDED_WIDTH,
      sidebar_mode: 'expanded',
    });
  };

  const snapToDot = () => {
    // Preferência desligada: nunca vira bolinha, fica recolhido fixo.
    if (!sidebarTotallyHidden.value) {
      snapToCollapsed();
      return;
    }
    sidebarWidth.value = MIN_WIDTH;
    sidebarMode.value = 'dot';
    updateUISettings({ sidebar_width: MIN_WIDTH, sidebar_mode: 'dot' });
  };

  // Desligar a preferência com a bolinha na tela traz o recolhido fixo
  // de volta na hora, sem esperar recarregar.
  watch(sidebarTotallyHidden, hidden => {
    if (!hidden && sidebarMode.value === 'dot') snapToCollapsed();
  });

  return {
    sidebarWidth,
    sidebarMode,
    isCollapsed,
    setSidebarWidth,
    saveWidth,
    snapToCollapsed,
    snapToExpanded,
    snapToDot,
    sidebarTotallyHidden,
    MIN_WIDTH,
    MAX_WIDTH,
    COLLAPSED_THRESHOLD,
    DEFAULT_WIDTH,
    EXPANDED_WIDTH,
  };
}

export function usePopoverState() {
  const setActivePopover = name => {
    clearTimeout(globalCloseTimeout);
    activePopover.value = name;
  };

  const closeActivePopover = () => {
    activePopover.value = null;
  };

  const scheduleClose = (delay = 150) => {
    clearTimeout(globalCloseTimeout);
    globalCloseTimeout = setTimeout(() => {
      closeActivePopover();
    }, delay);
  };

  const cancelClose = () => {
    clearTimeout(globalCloseTimeout);
  };

  return {
    activePopover,
    setActivePopover,
    closeActivePopover,
    scheduleClose,
    cancelClose,
  };
}

export function useSidebarContext() {
  const context = inject(SidebarControl, null);
  if (context === null) {
    throw new Error(`Component is missing a parent <Sidebar /> component.`);
  }

  const router = useRouter();
  const { shouldShow } = usePolicy();

  const resolvePath = to => {
    if (to) return router.resolve(to)?.path || '/';
    return '/';
  };

  // Helper to find route definition by name without resolving
  const findRouteByName = name => {
    const routes = router.getRoutes();
    return routes.find(route => route.name === name);
  };

  const resolvePermissions = to => {
    if (!to) return [];

    // If navigationPath param exists, get the target route definition
    if (to.params?.navigationPath) {
      const targetRoute = findRouteByName(to.params.navigationPath);
      return targetRoute?.meta?.permissions ?? [];
    }

    return router.resolve(to)?.meta?.permissions ?? [];
  };

  const resolveFeatureFlag = to => {
    if (!to) return '';

    // If navigationPath param exists, get the target route definition
    if (to.params?.navigationPath) {
      const targetRoute = findRouteByName(to.params.navigationPath);
      return targetRoute?.meta?.featureFlag || '';
    }

    return router.resolve(to)?.meta?.featureFlag || '';
  };

  const resolveInstallationType = to => {
    if (!to) return [];

    // If navigationPath param exists, get the target route definition
    if (to.params?.navigationPath) {
      const targetRoute = findRouteByName(to.params.navigationPath);
      return targetRoute?.meta?.installationTypes || [];
    }

    return router.resolve(to)?.meta?.installationTypes || [];
  };

  const isAllowed = to => {
    const permissions = resolvePermissions(to);
    const featureFlag = resolveFeatureFlag(to);
    const installationType = resolveInstallationType(to);

    return shouldShow(featureFlag, permissions, installationType);
  };

  return {
    ...context,
    resolvePath,
    resolvePermissions,
    resolveFeatureFlag,
    isAllowed,
  };
}

export function provideSidebarContext(context) {
  provide(SidebarControl, context);
}
