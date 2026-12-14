<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';

// Gavetinha lateral do card, igual à referência: ao passar o mouse
// no card, os ícones coloridos aparecem na lateral; passar o mouse
// em cada ícone mostra o nome dele. No celular (sem hover), o botão
// de três pontinhos abre e fecha a gavetinha com toque.
defineProps({
  actions: {
    type: Array,
    required: true,
  },
});

const emit = defineEmits(['action']);
const { t } = useI18n();
const openOnTouch = ref(false);
</script>

<template>
  <div
    class="leads-no-drag absolute right-1 top-1/2 z-20 flex -translate-y-1/2 flex-col items-end gap-1"
    @click.stop
    @mousedown.stop
    @pointerdown.stop
    @touchstart.stop
  >
    <button
      type="button"
      class="flex size-8 items-center justify-center rounded-full bg-white/90 text-slate-500 shadow ring-1 ring-slate-200 transition hover:text-violet-600 dark:bg-slate-800/90 dark:ring-slate-600 md:hidden"
      :aria-label="t('KANBAN.MORE_ACTIONS')"
      :title="t('KANBAN.MORE_ACTIONS')"
      @click.stop="openOnTouch = !openOnTouch"
    >
      <span class="i-lucide-ellipsis-vertical text-base" />
    </button>
    <div
      class="flex-col gap-1 rounded-xl bg-white/95 p-1 shadow-lg ring-1 ring-slate-200 transition-all duration-150 dark:bg-slate-800/95 dark:ring-slate-600"
      :class="
        openOnTouch
          ? 'flex opacity-100'
          : 'pointer-events-none flex translate-x-1 opacity-0 group-hover:pointer-events-auto group-hover:translate-x-0 group-hover:opacity-100 group-focus-within:pointer-events-auto group-focus-within:translate-x-0 group-focus-within:opacity-100'
      "
    >
      <button
        v-for="action in actions"
        :key="action.key"
        type="button"
        class="group/action relative flex size-8 items-center justify-center rounded-lg transition hover:bg-slate-100 dark:hover:bg-slate-700"
        :class="action.colorClass"
        :aria-label="action.label"
        @click.stop="emit('action', action.key)"
      >
        <span class="text-base" :class="action.icon" />
        <span
          class="pointer-events-none absolute right-full top-1/2 mr-1.5 -translate-y-1/2 whitespace-nowrap rounded-md bg-slate-900 px-2 py-1 text-xs font-medium text-white opacity-0 shadow transition group-hover/action:opacity-100 dark:bg-slate-100 dark:text-slate-900"
        >
          {{ action.label }}
        </span>
      </button>
    </div>
  </div>
</template>
