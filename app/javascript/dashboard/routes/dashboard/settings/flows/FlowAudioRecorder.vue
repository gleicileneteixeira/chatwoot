<script setup>
import { ref, computed, onBeforeUnmount } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';

const emit = defineEmits(['use']);
const { t } = useI18n();

const recording = ref(false);
const seconds = ref(0);
const previewUrl = ref('');
const recordedBlob = ref(null);

let recorder = null;
let stream = null;
let chunks = [];
let timer = null;

const timerLabel = computed(() => {
  const mm = String(Math.floor(seconds.value / 60)).padStart(2, '0');
  const ss = String(seconds.value % 60).padStart(2, '0');
  return `${mm}:${ss}`;
});

const stopStream = () => {
  stream?.getTracks().forEach(track => track.stop());
  stream = null;
};

const clearTimer = () => {
  if (timer) clearInterval(timer);
  timer = null;
};

const discard = () => {
  if (previewUrl.value) URL.revokeObjectURL(previewUrl.value);
  previewUrl.value = '';
  recordedBlob.value = null;
  seconds.value = 0;
};

const startRecording = async () => {
  if (!navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === 'undefined') {
    useAlert(t('CONVERSATION_FLOW.BUILDER.RECORD_UNSUPPORTED'));
    return;
  }
  discard();
  try {
    stream = await navigator.mediaDevices.getUserMedia({ audio: true });
  } catch {
    useAlert(t('CONVERSATION_FLOW.BUILDER.MIC_ERROR'));
    return;
  }
  const mimeType = [
    'audio/ogg;codecs=opus',
    'audio/webm;codecs=opus',
    'audio/mp4',
  ].find(type => MediaRecorder.isTypeSupported(type));
  recorder = new MediaRecorder(stream, mimeType ? { mimeType } : undefined);
  chunks = [];
  recorder.ondataavailable = event => {
    if (event.data.size) chunks.push(event.data);
  };
  recorder.onstop = () => {
    recordedBlob.value = new Blob(chunks, { type: recorder.mimeType || 'audio/webm' });
    previewUrl.value = URL.createObjectURL(recordedBlob.value);
    stopStream();
  };
  recorder.start();
  recording.value = true;
  seconds.value = 0;
  timer = setInterval(() => { seconds.value += 1; }, 1000);
};

const stopRecording = () => {
  clearTimer();
  recording.value = false;
  recorder?.stop();
};

const useRecording = () => {
  if (!recordedBlob.value) return;
  const ext = recordedBlob.value.type.includes('ogg')
    ? 'ogg'
    : recordedBlob.value.type.includes('mp4')
      ? 'm4a'
      : 'webm';
  emit('use', new File([recordedBlob.value], `gravacao-${Date.now()}.${ext}`, {
    type: recordedBlob.value.type,
  }));
  discard();
};

onBeforeUnmount(() => {
  clearTimer();
  if (recording.value) recorder?.stop();
  stopStream();
  discard();
});
</script>

<template>
  <div class="mt-3 min-w-0">
    <div v-if="!previewUrl" class="flex min-w-0 items-center gap-2">
      <button
        v-if="!recording"
        type="button"
        class="shrink-0 rounded-lg border border-n-strong px-3 py-2 text-xs font-medium text-n-slate-12"
        @click="startRecording"
      >
        {{ t('CONVERSATION_FLOW.BUILDER.RECORD_AUDIO') }}
      </button>
      <template v-else>
        <span class="flex min-w-0 items-center gap-1.5 text-xs font-medium text-n-slate-12">
          <span class="size-2 shrink-0 animate-pulse rounded-full bg-n-ruby-9" />
          {{ timerLabel }}
        </span>
        <button
          type="button"
          class="shrink-0 rounded-lg border border-n-strong px-3 py-2 text-xs font-medium text-n-slate-12"
          @click="stopRecording"
        >
          {{ t('CONVERSATION_FLOW.BUILDER.STOP_RECORDING') }}
        </button>
      </template>
    </div>
    <div v-else class="min-w-0">
      <audio :src="previewUrl" controls class="w-full min-w-0 max-w-full" />
      <div class="mt-2 flex flex-wrap gap-2">
        <button
          type="button"
          class="rounded-lg bg-n-violet-9 px-3 py-2 text-xs font-medium text-white"
          @click="useRecording"
        >
          {{ t('CONVERSATION_FLOW.BUILDER.USE_RECORDING') }}
        </button>
        <button
          type="button"
          class="rounded-lg border border-n-strong px-3 py-2 text-xs font-medium text-n-slate-12"
          @click="discard"
        >
          {{ t('CONVERSATION_FLOW.BUILDER.DISCARD_RECORDING') }}
        </button>
      </div>
    </div>
  </div>
</template>
