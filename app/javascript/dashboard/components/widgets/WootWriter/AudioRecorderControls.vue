<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// Dois botões só, ao lado do enviar: o primeiro é pausa enquanto
// grava e vira play no mesmo lugar quando pausa (ouvir a prévia);
// tocando a prévia, ele volta a ser pausa. O microfone vermelho
// continua a gravação pausada e, depois que a prévia encerrou a
// gravação, grava de novo. Nada de dois botões de pausa/play nem
// dois microfones.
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
  'restartRecording',
]);

const { t } = useI18n();

const isRecording = computed(() => !props.recordingAudioState);
const isRecordingPaused = computed(
  () => props.recordingAudioState === 'recording-paused'
);
const isPreview = computed(() =>
  ['stopped', 'paused', 'playing'].includes(props.recordingAudioState)
);

const primaryIcon = computed(() =>
  isRecording.value || props.recordingAudioState === 'playing'
    ? 'i-ph-pause-fill'
    : 'i-ph-play-fill'
);
const primaryLabel = computed(() => {
  if (isRecording.value) {
    return t('CONVERSATION.REPLYBOX.TIP_PAUSE_AUDIO_RECORDING');
  }
  if (props.recordingAudioState === 'playing') {
    return t('CONVERSATION.REPLYBOX.TIP_PAUSE_RECORDED_AUDIO');
  }
  return t('CONVERSATION.REPLYBOX.TIP_PLAY_RECORDED_AUDIO');
});
const onPrimaryClick = () => {
  if (isRecording.value) {
    emit('pauseRecording');
  } else {
    emit('listenPreview');
  }
};

const canUseMicrophone = computed(
  () => isRecordingPaused.value || isPreview.value
);
const microphoneLabel = computed(() =>
  isPreview.value
    ? t('CONVERSATION.REPLYBOX.COMPACT.RECORD_AGAIN')
    : t('CONVERSATION.REPLYBOX.TIP_RESUME_AUDIO_RECORDING')
);
const onMicrophoneClick = () => {
  if (isPreview.value) {
    emit('restartRecording');
  } else {
    emit('resumeRecording');
  }
};
</script>

<template>
  <div
    class="flex shrink-0 items-center gap-0.5 rounded-full border border-n-weak bg-n-solid-1 p-0.5"
  >
    <button
      type="button"
      v-tooltip.top="primaryLabel"
      :aria-label="primaryLabel"
      class="flex size-9 items-center justify-center rounded-full text-n-slate-12 transition hover:bg-n-alpha-2"
      @click="onPrimaryClick"
    >
      <span class="size-4" :class="primaryIcon" />
    </button>
    <button
      type="button"
      v-tooltip.top="microphoneLabel"
      :aria-label="microphoneLabel"
      :disabled="!canUseMicrophone"
      class="flex size-9 items-center justify-center rounded-full text-n-ruby-11 transition enabled:hover:bg-n-alpha-2 disabled:opacity-30"
      @click="onMicrophoneClick"
    >
      <span class="i-ph-microphone size-4" />
    </button>
  </div>
</template>
