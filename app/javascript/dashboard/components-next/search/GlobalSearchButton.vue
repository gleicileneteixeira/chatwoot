<script setup>
import { nextTick, ref } from 'vue';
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

const close = () => {
  isOpen.value = false;
};

const open = async () => {
  isOpen.value = true;
  await nextTick();
  inputRef.value?.focus();
  inputRef.value?.select();
};

const submit = () => {
  const query = term.value.trim();
  close();
  router.push(accountScopedRoute('search', {}, query ? { q: query } : {}));
};
</script>

<template>
  <button
    type="button"
    v-tooltip.top-end="$t('CHAT_LIST.SEARCH.GLOBAL')"
    :aria-label="$t('CHAT_LIST.SEARCH.GLOBAL')"
    :aria-expanded="isOpen"
    :class="buttonClass"
    @click="open"
  >
    <span class="i-lucide-search size-4" />
  </button>
  <!-- Campo flutuante fixo e centralizado: largura limitada à tela
    (100vw - 2rem), então nunca é cortado, no desktop nem no celular. -->
  <Teleport to="body">
    <div v-if="isOpen" class="fixed inset-0 z-[100]">
      <div class="absolute inset-0 bg-n-alpha-black2" @click="close" />
      <div
        role="dialog"
        aria-modal="true"
        :aria-label="$t('CHAT_LIST.SEARCH.GLOBAL')"
        class="absolute left-1/2 top-16 flex w-[min(28rem,calc(100vw-2rem))] -translate-x-1/2 items-center gap-1 rounded-xl border border-n-weak bg-n-solid-1 p-1.5 shadow-lg"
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
