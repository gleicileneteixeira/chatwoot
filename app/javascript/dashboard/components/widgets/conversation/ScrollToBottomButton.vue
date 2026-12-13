<script setup>
import { useI18n } from 'vue-i18n';

// Setinha estilo WhatsApp: aparece no cantinho direito quando a pessoa
// subiu as mensagens uma certa quantidade; clicando, desce para a
// última mensagem. Compartilhada pela tela de Conversas e pela janela
// flutuante do Leads. Quem usa posiciona com classes (bottom/right) e
// decide quando mostrar (show), sem ocupar espaço da conversa.
defineProps({
  show: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['click']);

const { t } = useI18n();
</script>

<template>
  <button
    type="button"
    :title="t('CONVERSATION.SCROLL_TO_BOTTOM')"
    :aria-label="t('CONVERSATION.SCROLL_TO_BOTTOM')"
    :aria-hidden="!show"
    :tabindex="show ? 0 : -1"
    class="absolute z-20 flex size-9 items-center justify-center rounded-full border border-n-weak bg-white text-n-slate-11 shadow-lg transition-all duration-200 hover:bg-n-alpha-1 dark:bg-n-solid-3 dark:text-n-slate-12"
    :class="
      show
        ? 'pointer-events-auto translate-y-0 opacity-100'
        : 'pointer-events-none translate-y-2 opacity-0'
    "
    @click="emit('click')"
  >
    <span class="i-lucide-chevron-down size-5" />
  </button>
</template>
