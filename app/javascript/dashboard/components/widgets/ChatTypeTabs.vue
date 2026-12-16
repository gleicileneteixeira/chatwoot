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
  <nav
    ref="pillsRef"
    class="flex w-full gap-1.5 overflow-x-auto px-3 pb-1.5 [scrollbar-width:thin] [&::-webkit-scrollbar]:h-1 [&::-webkit-scrollbar-thumb]:rounded-full [&::-webkit-scrollbar-thumb]:bg-n-slate-6 [&::-webkit-scrollbar-track]:bg-transparent"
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
</template>
