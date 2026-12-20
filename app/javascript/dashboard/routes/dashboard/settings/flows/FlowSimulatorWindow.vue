<script setup>
import { ref, nextTick, watch } from 'vue';
import { useI18n } from 'vue-i18n';

const props = defineProps({
  open: { type: Boolean, default: false },
  flowName: { type: String, default: '' },
  runSimulation: { type: Function, required: true },
  triggerKeywords: { type: Array, default: () => [] },
});
const emit = defineEmits(['close']);
const { t } = useI18n();
const minimized = ref(false);
const draft = ref('');
const busy = ref(false);
const error = ref('');
const chat = ref([]); // { from: 'lead'|'bot', text, options }
const replies = ref([]);
const shownBot = ref(0);
const status = ref('');
const waitingOptions = ref([]);
const log = ref([]);
const showLog = ref(false);
const scrollBox = ref(null);
let generation = 0;

const scrollDown = async () => {
  await nextTick();
  if (scrollBox.value) scrollBox.value.scrollTop = scrollBox.value.scrollHeight;
};
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));

const reveal = async (payload, gen) => {
  const messages = payload.messages || [];
  for (let i = shownBot.value; i < messages.length; i += 1) {
    const message = messages[i];
    const delay = Math.min(Number(message.delay_before || 0), 30);
    busy.value = true;
    await wait(Math.max(600, delay * 1000)); // 3s padrão entre mensagens + delay do nó
    if (gen !== generation) return;
    chat.value.push({ from: 'bot', text: message.text || message, options: message.options || [] });
    shownBot.value = i + 1;
    await scrollDown();
  }
  busy.value = false;
  status.value = payload.status || '';
  waitingOptions.value = payload.waiting_for_reply ? payload.waiting_options || [] : [];
  log.value = payload.log || [];
  await scrollDown();
};

const run = async () => {
  const gen = generation;
  error.value = '';
  busy.value = true;
  try {
    const payload = await props.runSimulation([...replies.value]);
    if (gen !== generation) return;
    await reveal(payload, gen);
  } catch (e) {
    if (gen === generation) {
      error.value = e?.message || String(e);
      busy.value = false;
    }
  }
};

const restart = async () => {
  generation += 1;
  chat.value = [];
  replies.value = [];
  shownBot.value = 0;
  status.value = '';
  waitingOptions.value = [];
  log.value = [];
  minimized.value = false;
  if (!props.triggerKeywords.length) await run();
};

const send = async text => {
  const value = (text ?? draft.value).trim();
  if (!value || busy.value) return;
  draft.value = '';
  waitingOptions.value = [];
  chat.value.push({ from: 'lead', text: value, options: [] });
  replies.value.push(value);
  await scrollDown();
  await run();
};

watch(
  () => props.open,
  isOpen => {
    if (isOpen) restart();
  }
);
</script>

<template>
  <div
    v-if="open"
    class="fixed bottom-4 right-4 z-50 flex w-[min(24rem,calc(100vw-2rem))] flex-col overflow-hidden rounded-2xl border border-n-strong bg-n-background shadow-2xl"
    :class="minimized ? 'h-14' : 'h-[min(34rem,calc(100dvh-2rem))]'"
  >
    <header class="flex items-center gap-2 bg-gradient-to-r from-n-blue-9 to-n-violet-9 px-3 py-2 text-white">
      <span class="flex size-8 shrink-0 items-center justify-center rounded-full bg-white/20 text-sm font-bold">▶</span>
      <div class="min-w-0 flex-1">
        <p class="truncate text-sm font-semibold">{{ t('CONVERSATION_FLOW.BUILDER.SIM_TITLE') }}</p>
        <p class="truncate text-xs text-white/80">{{ flowName }} · {{ t('CONVERSATION_FLOW.BUILDER.SIM_LEAD') }}</p>
      </div>
      <button type="button" class="rounded-lg px-2 py-1 text-xs hover:bg-white/20" @click="restart">
        {{ t('CONVERSATION_FLOW.BUILDER.SIM_RESTART') }}
      </button>
      <button
        type="button"
        class="rounded-lg px-2 py-1 text-sm hover:bg-white/20"
        :aria-label="t('CONVERSATION_FLOW.BUILDER.SIM_MINIMIZE')"
        @click="minimized = !minimized"
      >
        —
      </button>
      <button
        type="button"
        class="rounded-lg px-2 py-1 text-sm hover:bg-white/20"
        :aria-label="t('CONVERSATION_FLOW.BUILDER.SIM_CLOSE')"
        @click="emit('close')"
      >
        ✕
      </button>
    </header>

    <template v-if="!minimized">
      <p class="bg-n-alpha-2 px-3 py-1.5 text-center text-[11px] text-n-slate-11">
        {{ t('CONVERSATION_FLOW.BUILDER.SIM_ISOLATED') }}
      </p>
      <div ref="scrollBox" class="min-h-0 flex-1 space-y-2 overflow-y-auto bg-n-alpha-1 p-3">
        <div
          v-for="(message, index) in chat"
          :key="index"
          class="flex"
          :class="message.from === 'lead' ? 'justify-start' : 'justify-end'"
        >
          <div
            class="max-w-[85%] whitespace-pre-wrap break-words rounded-2xl px-3 py-2 text-sm shadow-sm"
            :class="
              message.from === 'lead'
                ? 'rounded-bl-md bg-n-background text-n-slate-12'
                : 'rounded-br-md bg-n-blue-9 text-white'
            "
          >
            {{ message.text }}
          </div>
        </div>
        <p v-if="busy" class="text-right text-xs italic text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.SIM_TYPING') }}
        </p>
        <p v-if="error" class="rounded-lg bg-red-50 px-3 py-2 text-xs text-red-700 dark:bg-red-950 dark:text-red-300">
          {{ error }}
        </p>
        <p v-if="status && status !== 'waiting' && !busy" class="text-center text-xs text-n-slate-11">
          {{ t('CONVERSATION_FLOW.BUILDER.SIM_ENDED') }} ({{ status }})
        </p>
        <div v-if="waitingOptions.length && !busy" class="flex flex-wrap justify-end gap-1.5">
          <button
            v-for="option in waitingOptions"
            :key="option"
            type="button"
            class="rounded-full border border-n-blue-9 bg-n-background px-3 py-1.5 text-xs font-semibold text-n-blue-11 hover:bg-n-blue-3"
            @click="send(option)"
          >
            {{ option }}
          </button>
        </div>
      </div>

      <div v-if="showLog" class="max-h-28 overflow-y-auto border-t border-n-weak px-3 py-2">
        <p v-for="(line, index) in log" :key="index" class="break-words text-[11px] text-n-slate-11">
          {{ line.entry || line }}
        </p>
      </div>
      <footer class="flex items-center gap-2 border-t border-n-weak p-2">
        <button
          type="button"
          class="shrink-0 rounded-lg px-2 py-2 text-xs text-n-slate-11 hover:bg-n-alpha-2"
          @click="showLog = !showLog"
        >
          {{ t('CONVERSATION_FLOW.BUILDER.SIM_LOG') }}
        </button>
        <input
          v-model="draft"
          type="text"
          class="min-w-0 flex-1 rounded-full border border-n-strong bg-n-background px-3 py-2 text-sm text-n-slate-12"
          :placeholder="t('CONVERSATION_FLOW.BUILDER.SIM_PLACEHOLDER')"
          @keyup.enter="send()"
        />
        <button
          type="button"
          :disabled="busy || !draft.trim()"
          class="shrink-0 rounded-full bg-n-blue-9 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50"
          @click="send()"
        >
          {{ t('CONVERSATION_FLOW.BUILDER.SIM_SEND') }}
        </button>
      </footer>
    </template>
  </div>
</template>
