<script setup>
import { computed } from 'vue';
import BaseBubble from './Base.vue';
import AudioChip from 'next/message/chips/Audio.vue';
import { useMessageContext } from '../provider.js';

const { attachments } = useMessageContext();

const attachment = computed(() => {
  return attachments.value[0];
});
</script>

<template>
  <!-- !rounded-xl: o player interno já é rounded-xl nos 4 cantos; sem
       isto, o cantinho quase quadrado da bolha (rounded-*-sm embaixo e,
       agrupado, em cima) sobra atrás da volta oval do player. -->
  <BaseBubble class="bg-transparent !rounded-xl" data-bubble-name="audio">
    <AudioChip
      :attachment="attachment"
      class="p-2 text-n-slate-12 skip-context-menu"
    />
  </BaseBubble>
</template>
