<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// Controles da gravação agrupados, um seguido do outro, ao lado do
// enviar — nada de botão longe ou escondido sobre a onda. Os três
// ficam sempre visíveis; cada um acende só no estado em que funciona:
// pausar gravando, continuar gravando quando pausado e ouvir na
// prévia (ouvir com a gravação pausada encerra a gravação e toca).
const props = defineProps({
  recordingAudioState: {
    type: String,
    default: '',
  },
});

const emit = defineEmits([
  'pauseRecording',
  'resumeRecording',
  'listenPreview',
]);

const { t } = useI18n();

const canPause = computed(() => !props.recordingAudioState);
const canResume = computed(
  () => props.recordingAudioState === 'recording-paused'
);
const canListen = computed(() =>
  ['recording-paused', 'stopped', 'paused', 'playing'].includes(
    props.recordingAudioState
  )
);
const listenIcon = computed(() =>
  props.recordingAudioState === 'playing'
    ? 'i-ph-pause-fill'
    : 'i-ph-play-fill'
);
const listenLabel = computed(() =>
  props.recordingAudioState === 'playing'
    ? t('CONVERSATION.REPLYBOX.TIP_PAUSE_RECORDED_AUDIO')
    : t('CONVERSATION.REPLYBOX.TIP_PLAY_RECORDED_AUDIO')
);
</script>

<template>
  <div
    class="flex shrink-0 items-center gap-0.5 rounded-full border border-n-weak bg-n-solid-1 p-0.5"
  >
    <button
      type="button"
      v-tooltip.top="t('CONVERSATION.REPLYBOX.TIP_PAUSE_AUDIO_RECORDING')"
      :aria-label="t('CONVERSATION.REPLYBOX.TIP_PAUSE_AUDIO_RECORDING')"
      :disabled="!canPause"
      class="flex size-9 items-center justify-center rounded-full text-n-slate-12 transition enabled:hover:bg-n-alpha-2 disabled:opacity-30"
      @click="emit('pauseRecording')"
    >
      <span class="i-ph-pause-fill size-4" />
    </button>
    <button
      type="button"
      v-tooltip.top="t('CONVERSATION.REPLYBOX.TIP_RESUME_AUDIO_RECORDING')"
      :aria-label="t('CONVERSATION.REPLYBOX.TIP_RESUME_AUDIO_RECORDING')"
      :disabled="!canResume"
      class="flex size-9 items-center justify-center rounded-full text-n-ruby-11 transition enabled:hover:bg-n-alpha-2 disabled:opacity-30"
      @click="emit('resumeRecording')"
    >
      <span class="i-ph-microphone size-4" />
    </button>
    <button
      type="button"
      v-tooltip.top="listenLabel"
      :aria-label="listenLabel"
      :disabled="!canListen"
      class="flex size-9 items-center justify-center rounded-full text-n-slate-12 transition enabled:hover:bg-n-alpha-2 disabled:opacity-30"
      @click="emit('listenPreview')"
    >
      <span class="size-4" :class="listenIcon" />
    </button>
  </div>
</template>
