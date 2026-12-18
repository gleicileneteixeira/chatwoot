<script setup>
import { computed } from 'vue';

const props = defineProps({
  isCollapsed: { type: Boolean, default: false },
  label: { type: String, required: true },
  to: { type: [String, Object], required: true },
  unreadCount: { type: [Number, String], default: 0 },
  // Avisos do sistema: secundários, nunca inflam o badge principal
  // (vermelho), que é só das conversas.
  systemCount: { type: [Number, String], default: 0 },
});

const emit = defineEmits(['navigate']);

const normalizedUnreadCount = computed(() => {
  const count = Number(props.unreadCount);
  return Number.isFinite(count) && count > 0 ? count : 0;
});

const displayUnreadCount = computed(() =>
  normalizedUnreadCount.value > 99 ? '99+' : String(normalizedUnreadCount.value)
);

const normalizedSystemCount = computed(() => {
  const count = Number(props.systemCount);
  return Number.isFinite(count) && count > 0 ? count : 0;
});

const displaySystemCount = computed(() =>
  normalizedSystemCount.value > 99 ? '99+' : String(normalizedSystemCount.value)
);
</script>

<template>
  <RouterLink
    data-test-id="sidebar-notifications-link"
    :to="to"
    :title="isCollapsed ? label : undefined"
    :aria-label="label"
    class="group flex items-center gap-2 rounded-lg p-1 text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12 min-w-0"
    :class="isCollapsed ? 'justify-center' : 'w-full'"
    active-class="bg-n-alpha-2 text-n-slate-12"
    @click="emit('navigate')"
  >
    <span class="relative grid size-8 flex-shrink-0 place-content-center">
      <span class="i-lucide-bell size-4 origin-top motion-safe:group-hover:animate-sidebar-bell" />
      <span
        v-if="isCollapsed && normalizedUnreadCount"
        data-test-id="sidebar-notifications-badge"
        class="absolute -right-1 -top-1 grid min-h-4 min-w-4 place-items-center rounded-full bg-n-ruby-9 px-1 text-[9px] font-medium leading-none text-white"
      >
        {{ displayUnreadCount }}
      </span>
      <span
        v-if="isCollapsed && normalizedSystemCount"
        data-test-id="sidebar-notifications-system-dot"
        class="absolute -bottom-0.5 -right-0.5 size-2 rounded-full bg-n-slate-8 ring-2 ring-n-solid-1"
      />
    </span>
    <span
      v-if="!isCollapsed"
      data-test-id="sidebar-notifications-label"
      class="min-w-0 flex-1 truncate text-sm"
    >
      {{ label }}
    </span>
    <span
      v-if="!isCollapsed && normalizedUnreadCount"
      data-test-id="sidebar-notifications-badge"
      class="grid h-5 min-w-5 flex-shrink-0 place-items-center rounded-full bg-n-ruby-9 px-1 text-xxs font-medium leading-3 text-white"
    >
      {{ displayUnreadCount }}
    </span>
    <span
      v-if="!isCollapsed && normalizedSystemCount"
      data-test-id="sidebar-notifications-system-badge"
      class="grid h-4 min-w-4 flex-shrink-0 place-items-center rounded-full bg-n-slate-4 px-1 text-[9px] font-medium leading-none text-n-slate-11"
    >
      {{ displaySystemCount }}
    </span>
  </RouterLink>
</template>
