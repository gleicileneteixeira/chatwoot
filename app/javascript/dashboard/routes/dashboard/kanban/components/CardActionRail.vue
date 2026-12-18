<script setup>
import { onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';

// Gavetinha do card: os ícones abrem na HORIZONTAL, a partir do
// cantinho direito do card (quase na linha de divisão). Não abre
// só de passar o mouse em qualquer lugar do card: só parando um
// pouco no cantinho ou clicando nele. O cantinho é invisível, sem
// nenhum desenho — só a área clicável. A barra cabe dentro do
// card (quebra em duas linhas horizontais se o card for estreito)
// e cada ícone mostra o nome ao passar o mouse.
defineProps({
  actions: {
    type: Array,
    required: true,
  },
});

const emit = defineEmits(['action']);
const { t } = useI18n();
const open = ref(false);
let hoverTimer = null;

const clearTimer = () => {
  if (hoverTimer) {
    clearTimeout(hoverTimer);
    hoverTimer = null;
  }
};

// Parou um pouco no cantinho: abre. Passou rápido: não abre.
const onTriggerEnter = () => {
  clearTimer();
  hoverTimer = setTimeout(() => {
    open.value = true;
  }, 350);
};

const onLeave = () => {
  clearTimer();
  open.value = false;
};

const onTriggerClick = () => {
  clearTimer();
  open.value = !open.value;
};

const onAction = key => {
  open.value = false;
  emit('action', key);
};

onBeforeUnmount(clearTimer);
</script>

<template>
  <div
    class="leads-no-drag pointer-events-none absolute inset-x-1 top-1/2 z-30 flex -translate-y-1/2 items-center justify-end"
    @mouseleave="onLeave"
    @click.stop
    @mousedown.stop
    @pointerdown.stop
    @touchstart.stop
  >
    <!-- Barra de largura cheia e ícones distribuídos por igual
      (justify-evenly): sem sobra de um lado só nem desalinhamento
      quando o número de ações muda de card para card. -->
    <div
      class="relative z-10 flex w-full flex-wrap items-center justify-evenly gap-0.5 rounded-xl bg-white/95 p-1 shadow-lg ring-1 ring-slate-200 transition-all duration-150 dark:bg-slate-800/95 dark:ring-slate-600"
      :class="
        open
          ? 'pointer-events-auto translate-x-0 opacity-100'
          : 'pointer-events-none translate-x-1 opacity-0'
      "
    >
      <button
        v-for="action in actions"
        :key="action.key"
        type="button"
        class="group/action relative flex size-7 shrink-0 items-center justify-center rounded-lg transition hover:bg-slate-100 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-violet-400 dark:hover:bg-slate-700"
        :class="action.colorClass"
        :aria-label="action.label"
        @click.stop="onAction(action.key)"
      >
        <span class="text-base" :class="action.icon" />
        <span
          class="pointer-events-none absolute bottom-full left-1/2 z-40 mb-1.5 -translate-x-1/2 whitespace-nowrap rounded-md bg-slate-900 px-2 py-1 text-xs font-medium text-white opacity-0 shadow transition group-hover/action:opacity-100 dark:bg-slate-100 dark:text-slate-900"
        >
          {{ action.label }}
        </span>
      </button>
    </div>
    <!-- Cantinho invisível: encostado na divisão direita do card,
         sem nenhum desenho. É só aqui que a gavetinha abre
         (parando o mouse ou clicando). -->
    <button
      type="button"
      class="pointer-events-auto absolute right-0 top-1/2 h-10 w-5 -translate-y-1/2 bg-transparent focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-violet-400"
      :aria-label="t('KANBAN.MORE_ACTIONS')"
      :aria-expanded="open"
      @mouseenter="onTriggerEnter"
      @click.stop="onTriggerClick"
      @focus="open = true"
    />
  </div>
</template>
