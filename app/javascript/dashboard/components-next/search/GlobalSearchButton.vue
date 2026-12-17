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

const toggle = () => {
  if (isOpen.value) {
    close();
  } else {
    open();
  }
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
    @click="toggle"
  >
    <span class="i-lucide-search size-4" />
  </button>
  <!-- Campo no topo da lista de conversas: teleportado para o alvo
    logo acima do primeiro contato (ChatList.vue), ocupando a largura
    da coluna em vez de flutuar centralizado sobre a tela. -->
  <Teleport to="#conversationSearchTarget">
    <div
      v-if="isOpen"
      role="search"
      :aria-label="$t('CHAT_LIST.SEARCH.GLOBAL')"
      class="flex w-full items-center gap-1 border-b border-n-weak px-3 py-2"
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
      <button
        type="button"
        :aria-label="$t('GENERAL.CLOSE')"
        class="grid size-8 shrink-0 place-content-center rounded-lg text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12"
        @click="close"
      >
        <span class="i-lucide-x size-4" />
      </button>
    </div>
  </Teleport>
</template>
