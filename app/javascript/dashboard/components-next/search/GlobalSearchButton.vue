<script setup>
import { nextTick, onBeforeUnmount, ref } from 'vue';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';

defineProps({
  buttonClass: {
    type: String,
    default:
      'grid size-8 shrink-0 place-content-center rounded-lg text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12',
  },
});

const router = useRouter();
const { accountScopedRoute } = useAccount();

const isOpen = ref(false);
const term = ref('');
const inputRef = ref(null);
const buttonRef = ref(null);
const panelStyle = ref({});

const GAP = 8;
const MAX_WIDTH = 448; // 28rem

// A caixa abre logo abaixo da lupa, nunca no meio da tela. Em Conversas
// ela fica dentro da coluna da esquerda (prévia de contatos), sem
// ultrapassar para os lados; nas demais telas, alinhada à direita da
// lupa e sempre dentro da janela (celular sem corte).
// A posição é recalculada a cada quadro enquanto a caixa está aberta:
// o menu lateral recolhe sozinho (bolinha) e a coluna anda para a
// esquerda sem disparar resize da janela — sem acompanhar, a caixa
// ficava congelada no lugar antigo, ultrapassando a coluna para a
// área da conversa.
let frameId = null;

const positionPanel = () => {
  const button = buttonRef.value;
  if (!button) return;
  const rect = button.getBoundingClientRect();
  const top = rect.bottom + GAP;
  const column = button.closest('.conversations-list-wrap');
  if (column) {
    const columnRect = column.getBoundingClientRect();
    panelStyle.value = {
      top: `${top}px`,
      left: `${columnRect.left + GAP}px`,
      width: `${Math.min(Math.max(columnRect.width - GAP * 2, 0), MAX_WIDTH)}px`,
    };
    return;
  }
  const width = Math.min(MAX_WIDTH, window.innerWidth - GAP * 2);
  const left = Math.min(
    Math.max(rect.right - width, GAP),
    window.innerWidth - width - GAP
  );
  panelStyle.value = {
    top: `${top}px`,
    left: `${left}px`,
    width: `${width}px`,
  };
};

const trackPanel = () => {
  positionPanel();
  frameId = window.requestAnimationFrame(trackPanel);
};

const stopTracking = () => {
  if (frameId !== null) window.cancelAnimationFrame(frameId);
  frameId = null;
};

const close = () => {
  isOpen.value = false;
  stopTracking();
};

const open = async () => {
  positionPanel();
  isOpen.value = true;
  stopTracking();
  trackPanel();
  await nextTick();
  positionPanel();
  inputRef.value?.focus();
  inputRef.value?.select();
};

onBeforeUnmount(stopTracking);

const submit = () => {
  const query = term.value.trim();
  close();
  router.push(accountScopedRoute('search', {}, query ? { q: query } : {}));
};
</script>

<template>
  <button
    ref="buttonRef"
    type="button"
    v-tooltip.top-end="$t('CHAT_LIST.SEARCH.GLOBAL')"
    :aria-label="$t('CHAT_LIST.SEARCH.GLOBAL')"
    :aria-expanded="isOpen"
    :class="buttonClass"
    @click="open"
  >
    <span class="i-lucide-search size-4" />
  </button>
  <!-- Campo flutuante ancorado abaixo da lupa (posição calculada em
    positionPanel; style inline é exceção orientada a dado, pois depende
    da posição real do botão/coluna na tela). -->
  <Teleport to="body">
    <div v-if="isOpen" class="fixed inset-0 z-[100]">
      <div class="absolute inset-0 bg-n-alpha-black2" @click="close" />
      <div
        role="dialog"
        aria-modal="true"
        :aria-label="$t('CHAT_LIST.SEARCH.GLOBAL')"
        :style="panelStyle"
        class="absolute flex items-center gap-1 rounded-xl border border-n-weak bg-n-solid-1 p-1.5 shadow-lg"
        @keydown.esc.prevent="close"
      >
        <input
          ref="inputRef"
          v-model="term"
          type="search"
          :placeholder="$t('CHAT_LIST.SEARCH.QUICK_PLACEHOLDER')"
          :aria-label="$t('CHAT_LIST.SEARCH.QUICK_PLACEHOLDER')"
          class="min-w-0 flex-1 rounded-lg border border-n-weak bg-n-alpha-1 px-2.5 py-1.5 text-sm text-n-slate-12 outline-none placeholder:text-n-slate-10 focus:border-n-brand"
          @keydown.enter.prevent="submit"
        />
        <button
          type="button"
          :aria-label="$t('CHAT_LIST.SEARCH.GLOBAL')"
          class="grid size-8 shrink-0 place-content-center rounded-lg bg-n-brand text-white hover:brightness-110"
          @click="submit"
        >
          <span class="i-lucide-search size-4" />
        </button>
      </div>
    </div>
  </Teleport>
</template>
