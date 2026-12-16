<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import { formatNumber } from '@chatwoot/utils';
import wootConstants from 'dashboard/constants/globals';

const props = defineProps({
  items: {
    type: Array,
    default: () => [],
  },
  activeTab: {
    type: String,
    default: wootConstants.ASSIGNEE_TYPE.ME,
  },
});

const emit = defineEmits(['chatTabChange']);

const pillsRef = ref(null);
const showTabsMenu = ref(false);

const activeTabIndex = computed(() => {
  return props.items.findIndex(item => item.key === props.activeTab);
});

const onTabChange = selectedTabIndex => {
  if (selectedTabIndex >= 0 && selectedTabIndex < props.items.length) {
    const selectedItem = props.items[selectedTabIndex];
    if (selectedItem.key !== props.activeTab) {
      emit('chatTabChange', selectedItem.key);
    }
  }
};

const onMenuTabChange = selectedTabIndex => {
  showTabsMenu.value = false;
  onTabChange(selectedTabIndex);
};

// Mantém a pílula ativa visível na rolagem horizontal, sem rolar a página.
const scrollActiveIntoView = async () => {
  await nextTick();
  const container = pillsRef.value;
  const active = container?.querySelector('[data-active="true"]');
  if (!container || !active) return;
  const target =
    active.offsetLeft - (container.clientWidth - active.clientWidth) / 2;
  container.scrollTo({ left: Math.max(target, 0), behavior: 'smooth' });
};

onMounted(scrollActiveIntoView);
watch(() => props.activeTab, scrollActiveIntoView);

const keyboardEvents = {
  'Alt+KeyN': {
    action: () => {
      if (props.activeTab === wootConstants.ASSIGNEE_TYPE.ALL) {
        onTabChange(0);
      } else {
        const nextIndex = (activeTabIndex.value + 1) % props.items.length;
        onTabChange(nextIndex);
      }
    },
  },
};

useKeyboardEvents(keyboardEvents);
</script>

<template>
  <div
    v-on-clickaway="() => (showTabsMenu = false)"
    class="relative flex w-full items-start gap-1.5 px-3"
    @keydown.esc="showTabsMenu = false"
  >
    <nav
      ref="pillsRef"
      class="flex min-w-0 flex-1 gap-1.5 overflow-x-auto pb-1.5 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
    >
      <button
        v-for="(item, index) in items"
        :key="item.key"
        type="button"
        :data-active="item.key === activeTab"
        :aria-current="item.key === activeTab ? 'page' : undefined"
        class="flex shrink-0 items-center gap-1 whitespace-nowrap rounded-full border px-2.5 py-1 text-xs font-medium"
        :class="
          item.key === activeTab
            ? 'border-transparent bg-n-brand/80 text-white'
            : 'border-n-weak/60 bg-n-alpha-2 text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12'
        "
        @click="onTabChange(index)"
      >
        {{ item.name }}
        <span
          v-if="item.count"
          class="text-[10px] leading-none"
          :class="item.key === activeTab ? 'text-white/80' : 'text-n-slate-10'"
        >
          {{ formatNumber(item.count) }}
        </span>
      </button>
    </nav>
    <button
      type="button"
      :aria-label="$t('CHAT_LIST.TABS_MENU_LABEL')"
      aria-haspopup="menu"
      :aria-expanded="showTabsMenu"
      class="flex shrink-0 items-center rounded-full border border-n-weak/60 bg-n-alpha-2 px-1.5 py-1 text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12"
      @click="showTabsMenu = !showTabsMenu"
    >
      <span
        class="i-lucide-chevron-down size-4 transition-transform"
        :class="{ 'rotate-180': showTabsMenu }"
      />
    </button>
    <div
      v-if="showTabsMenu"
      role="menu"
      class="absolute top-full z-50 -mt-1 flex max-h-72 min-w-44 flex-col gap-0.5 overflow-y-auto rounded-xl border border-n-weak bg-n-alpha-3 p-1 shadow-lg backdrop-blur-[100px] ltr:right-3 rtl:left-3 dark:border-n-strong/50"
    >
      <button
        v-for="(item, index) in items"
        :key="item.key"
        type="button"
        role="menuitemradio"
        :aria-checked="item.key === activeTab"
        class="flex items-center justify-between gap-6 whitespace-nowrap rounded-lg px-2.5 py-1.5 text-left text-xs font-medium text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
        :class="{ 'bg-n-alpha-2 text-n-slate-12': item.key === activeTab }"
        @click="onMenuTabChange(index)"
      >
        <span class="flex items-center gap-1.5">
          <span
            v-if="item.key === activeTab"
            class="i-lucide-check size-3.5 text-n-brand"
          />
          {{ item.name }}
        </span>
        <span v-if="item.count" class="text-[10px] leading-none text-n-slate-10">
          {{ formatNumber(item.count) }}
        </span>
      </button>
    </div>
  </div>
</template>
