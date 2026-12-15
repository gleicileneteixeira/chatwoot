<script setup>
import { ref } from 'vue';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';

const router = useRouter();
const { accountScopedRoute } = useAccount();

const term = ref('');

const submit = () => {
  const query = term.value.trim();
  router.push(accountScopedRoute('search', {}, query ? { q: query } : {}));
};
</script>

<template>
  <div class="px-3 pt-1 pb-2">
    <div
      class="flex items-center gap-2 rounded-full border border-n-weak bg-n-alpha-1 px-3 py-1.5 focus-within:border-n-brand"
    >
      <span class="i-lucide-search size-4 shrink-0 text-n-slate-10" />
      <input
        v-model="term"
        type="search"
        :placeholder="$t('CHAT_LIST.SEARCH.PLACEHOLDER_OR_NEW')"
        :aria-label="$t('CHAT_LIST.SEARCH.PLACEHOLDER_OR_NEW')"
        class="min-w-0 flex-1 bg-transparent text-sm text-n-slate-12 outline-none placeholder:text-n-slate-10"
        @keydown.enter.prevent="submit"
      />
    </div>
  </div>
</template>
