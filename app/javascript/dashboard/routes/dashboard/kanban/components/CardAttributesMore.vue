<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';

// "Ver mais" do card: os atributos do contato (e os campos do
// negócio) ficam recolhidos — fora da prévia, para dado sensível não
// aparecer em print/live — e só expandem no clique, como pílulas
// clicáveis que copiam o valor. Sem atributo preenchido, nada
// aparece no card.
const props = defineProps({
  items: {
    type: Array,
    default: () => [],
  },
});

const { t } = useI18n();
const expanded = ref(false);
const copiedKey = ref(null);

const copyValue = async item => {
  if (!item.value || !navigator?.clipboard) return;
  try {
    await navigator.clipboard.writeText(String(item.value));
    copiedKey.value = item.key;
    setTimeout(() => {
      if (copiedKey.value === item.key) copiedKey.value = null;
    }, 1500);
  } catch {
    // Sem acesso à área de transferência; o valor continua visível.
  }
};
</script>

<template>
  <div v-if="props.items.length > 0" class="mt-1">
    <button
      type="button"
      class="leads-no-drag flex min-h-7 items-center gap-0.5 text-[11px] leading-tight font-medium text-blue-600 hover:underline dark:text-blue-400"
      :aria-expanded="expanded"
      @pointerdown.stop
      @mousedown.stop
      @touchstart.stop
      @click.stop="expanded = !expanded"
    >
      {{ t(expanded ? 'KANBAN.SEE_LESS' : 'KANBAN.SEE_MORE') }}
      <span
        class="text-xs"
        :class="expanded ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
      />
    </button>
    <div v-if="expanded" class="flex flex-col items-start gap-0.5">
      <button
        v-for="item in props.items"
        :key="item.key"
        type="button"
        class="leads-no-drag flex max-w-full items-center gap-1 truncate rounded-md bg-slate-100 px-1.5 py-px text-[11px] leading-[14px] text-slate-700 hover:bg-slate-200 dark:bg-slate-700 dark:text-slate-200 dark:hover:bg-slate-600"
        :title="
          copiedKey === item.key ? t('KANBAN.COPIED') : t('KANBAN.COPY_VALUE')
        "
        @pointerdown.stop
        @mousedown.stop
        @touchstart.stop
        @click.stop="copyValue(item)"
      >
        <span class="truncate">
          <span class="font-semibold">{{ item.label }}:</span>
          {{ item.value }}
        </span>
        <span
          class="shrink-0 text-[10px]"
          :class="copiedKey === item.key ? 'i-lucide-check' : 'i-lucide-copy'"
        />
      </button>
    </div>
  </div>
</template>
