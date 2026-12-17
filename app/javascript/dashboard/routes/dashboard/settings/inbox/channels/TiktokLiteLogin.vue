<script setup>
import { ref, computed, watch, onMounted, onBeforeUnmount } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import InboxesAPI from 'dashboard/api/inboxes';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  inboxId: {
    type: Number,
    required: true,
  },
});

const POLL_INTERVAL_MS = 3000;

const { t } = useI18n();
const store = useStore();

const loginState = ref(null);
const bridgeError = ref(false);
const bridgeErrorDetail = ref('');
const isRequestingQr = ref(false);
const isSendingCode = ref(false);
const isSendingTap = ref(false);
const code = ref('');
const puzzleSrc = ref('');
const puzzleLoadError = ref(false);
const isLoadingPuzzle = ref(false);
const actionLog = ref([]);
const dragging = ref(false);
const dragStart = ref(null);
const dragMarker = ref({ x: 0, y: 0 });

let pollTimer = null;
let isFetchingState = false;
let pollFailures = 0;
let nextPollAt = 0;
let puzzleObjectUrl = null;

// Registro visível do que foi tentado no login: sem ele, enviar o
// código e não acontecer nada parece que o botão está quebrado.
const logAction = text => {
  const time = new Date().toLocaleTimeString('pt-BR');
  actionLog.value = [...actionLog.value.slice(-5), { time, text }];
  return time;
};

const state = computed(() => loginState.value?.state || '');
const username = computed(() => loginState.value?.username || '');
const qrImage = computed(() => loginState.value?.qr_image || '');
const prompt = computed(() => loginState.value?.prompt || {});
const promptLines = computed(() => prompt.value.lines || []);
const isConnected = computed(() => state.value === 'open');
// O TikTok nem sempre marca needs_code (ex.: código de 6 dígitos por
// e-mail): em estado "verify" o código é o caminho real, então o campo
// aparece sempre nesse estado.
const showCodeField = computed(
  () => state.value === 'verify' || prompt.value.needs_code
);
const showPuzzle = computed(
  () => prompt.value.captcha || prompt.value.has_screenshot
);

// A imagem do quebra-cabeça é baixada com o token de login (axios) e
// mostrada como endereço local; a tag <img> direto na URL não manda o
// token e o servidor devolve 401, então a imagem nunca aparecia.
const loadPuzzleImage = async () => {
  if (isLoadingPuzzle.value) return;
  isLoadingPuzzle.value = true;
  if (puzzleObjectUrl) {
    URL.revokeObjectURL(puzzleObjectUrl);
    puzzleObjectUrl = null;
  }
  puzzleSrc.value = '';
  puzzleLoadError.value = false;
  try {
    const blob = await store.dispatch(
      'inboxes/getTiktokLiteLoginPuzzle',
      props.inboxId
    );
    if (!blob || blob.size === 0) {
      puzzleLoadError.value = true;
      logAction(t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_PUZZLE_ERROR'));
      return;
    }
    puzzleObjectUrl = URL.createObjectURL(blob);
    puzzleSrc.value = puzzleObjectUrl;
  } catch (error) {
    puzzleLoadError.value = true;
    logAction(t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_PUZZLE_ERROR'));
  } finally {
    isLoadingPuzzle.value = false;
  }
};

watch(showPuzzle, isShown => {
  if (isShown && !puzzleSrc.value) loadPuzzleImage();
});
// Marker position is only known while dragging, so it is placed with a
// dynamic transform (the one styling exception in this component).
const markerStyle = computed(() => ({
  transform: `translate(${dragMarker.value.x}px, ${dragMarker.value.y}px) translate(-50%, -50%)`,
}));

const stopPolling = () => {
  if (pollTimer) {
    clearInterval(pollTimer);
    pollTimer = null;
  }
};

const fetchState = async () => {
  // Sem sobrepor pedidos se a ponte/WAHA demorar mais que o intervalo.
  if (isFetchingState) return;
  isFetchingState = true;
  try {
    const data = await store.dispatch(
      'inboxes/getTiktokLiteLoginState',
      props.inboxId
    );
    bridgeError.value = Boolean(data.error);
    bridgeErrorDetail.value = data.bridge_error || '';
    if (data.error && pollFailures === 0) {
      logAction(
        t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_BRIDGE_ERROR', {
          error: bridgeErrorDetail.value || data.error,
        })
      );
    }
    pollFailures = data.error ? pollFailures + 1 : 0;
    loginState.value = data.error ? null : data;
    // A foto pode falhar/demorar na primeira busca: enquanto o
    // quebra-cabeça estiver pedido e sem imagem, busca de novo a cada
    // consulta em vez de deixar a tela só com o texto, sem o que arrastar.
    if (showPuzzle.value && !puzzleSrc.value && !isLoadingPuzzle.value) {
      loadPuzzleImage();
    }
    if (data.state === 'open') {
      stopPolling();
    }
  } catch (error) {
    bridgeError.value = true;
    pollFailures += 1;
  } finally {
    isFetchingState = false;
    // Com a ponte/WAHA fora do ar, espaça as tentativas (3s -> até 30s)
    // em vez de bater 20x/minuto para sempre.
    const backoff = Math.min(pollFailures, 10) * POLL_INTERVAL_MS;
    nextPollAt = Date.now() + backoff;
  }
};

const startPolling = () => {
  stopPolling();
  pollTimer = setInterval(() => {
    if (document.hidden || Date.now() < nextPollAt) return;
    fetchState();
  }, POLL_INTERVAL_MS);
};

const requestQr = async () => {
  isRequestingQr.value = true;
  try {
    const ok = await store.dispatch(
      'inboxes/requestTiktokLiteLoginQr',
      props.inboxId
    );
    if (!ok) {
      useAlert(t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.QR_ERROR'));
      return;
    }
    logAction(t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_QR_REQUESTED'));
    await fetchState();
  } finally {
    isRequestingQr.value = false;
  }
};

const submitCode = async () => {
  if (!code.value.trim()) return;
  isSendingCode.value = true;
  try {
    const result = await store.dispatch('inboxes/submitTiktokLiteLoginCode', {
      inboxId: props.inboxId,
      code: code.value.trim(),
    });
    if (!result?.ok) {
      logAction(
        t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_CODE_FAILED', {
          error: result?.error || t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.CODE_ERROR'),
        })
      );
      useAlert(t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.CODE_ERROR'));
      return;
    }
    logAction(t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_CODE_SENT'));
    code.value = '';
    await fetchState();
    logAction(
      t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_CODE_STATE', {
        state: loginState.value?.state || '',
      })
    );
  } finally {
    isSendingCode.value = false;
  }
};

// O TikTok só manda o código depois de tocar na opção "Email" da janela
// "Verify it's really you": a ponte clica no botão Email detectado
// (POST /login/email), sem toque por coordenada.
const sendEmailCode = async () => {
  isSendingTap.value = true;
  try {
    const result = await store.dispatch(
      'inboxes/requestTiktokLiteLoginEmail',
      props.inboxId
    );
    if (!result?.ok) {
      logAction(
        t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_EMAIL_CODE_FAILED', {
          error:
            result?.error || t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.TAP_ERROR'),
        })
      );
      useAlert(t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.TAP_ERROR'));
      return;
    }
    logAction(
      t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_EMAIL_CODE_REQUESTED')
    );
    await fetchState();
  } finally {
    isSendingTap.value = false;
  }
};

const retryPuzzleImage = () => {
  loadPuzzleImage();
};

const dragPoint = event => {
  const rect = event.currentTarget.getBoundingClientRect();
  return {
    x: Math.min(Math.max((event.clientX - rect.left) / rect.width, 0), 1),
    y: Math.min(Math.max((event.clientY - rect.top) / rect.height, 0), 1),
    px: event.clientX - rect.left,
    py: event.clientY - rect.top,
  };
};

const onDragStart = event => {
  event.currentTarget.setPointerCapture(event.pointerId);
  const point = dragPoint(event);
  dragging.value = true;
  dragStart.value = { x: point.x, y: point.y };
  dragMarker.value = { x: point.px, y: point.py };
};

const onDragMove = event => {
  if (!dragging.value) return;
  const point = dragPoint(event);
  dragMarker.value = { x: point.px, y: point.py };
};

const onDragEnd = async event => {
  if (!dragging.value || !dragStart.value) return;
  dragging.value = false;
  const point = dragPoint(event);
  isSendingTap.value = true;
  try {
    const ok = await store.dispatch('inboxes/submitTiktokLiteLoginTap', {
      inboxId: props.inboxId,
      tap: {
        x: dragStart.value.x,
        y: dragStart.value.y,
        x2: point.x,
        y2: point.y,
      },
    });
    if (!ok) {
      useAlert(t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.TAP_ERROR'));
      return;
    }
    await fetchState();
    // O TikTok pode trocar o quebra-cabeça depois de um arrastar: buscar
    // a imagem de novo para não mostrar a foto velha na próxima tentativa.
    loadPuzzleImage();
  } finally {
    isSendingTap.value = false;
    dragStart.value = null;
  }
};

onMounted(async () => {
  await fetchState();
  if (showPuzzle.value) loadPuzzleImage();
  if (!isConnected.value) {
    startPolling();
  }
});

onBeforeUnmount(() => {
  stopPolling();
  if (puzzleObjectUrl) URL.revokeObjectURL(puzzleObjectUrl);
});
</script>

<template>
  <div class="flex flex-col gap-4">
    <h3 class="text-sm font-medium text-n-slate-12">
      {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.TITLE') }}
    </h3>

    <div
      v-if="bridgeError"
      class="flex items-center px-3 py-2 text-sm border rounded-xl bg-n-amber-3 border-n-amber-4 text-n-amber-11"
    >
      <span>
        {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.BRIDGE_ERROR') }}
        <span v-if="bridgeErrorDetail" class="block">
          {{
            $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.BRIDGE_ERROR_DETAIL', {
              error: bridgeErrorDetail,
            })
          }}
        </span>
      </span>
    </div>

    <div
      v-if="isConnected"
      class="flex items-center gap-3 px-3 py-2 text-sm border rounded-xl bg-n-teal-3 border-n-teal-4 text-n-teal-11"
    >
      <span>{{
        username
          ? $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.CONNECTED', { username })
          : $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.CONNECTED_NO_ACCOUNT')
      }}</span>
    </div>

    <div v-else-if="qrImage" class="flex flex-col items-center gap-3">
      <img
        :src="qrImage"
        :alt="$t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.QR_ALT')"
        class="w-64 h-64 rounded-xl border border-n-slate-6 bg-n-solid-1"
      />
      <p class="text-sm text-n-slate-11 text-center">
        {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.SCAN_QR') }}
      </p>
      <NextButton
        slate
        outline
        type="button"
        :is-loading="isRequestingQr"
        :label="$t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.REFRESH_QR_BUTTON')"
        @click="requestQr()"
      />
    </div>

    <div v-else class="flex flex-col items-start gap-3">
      <p class="text-sm text-n-slate-11">
        {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.WAITING') }}
      </p>
      <NextButton
        slate
        outline
        type="button"
        :is-loading="isRequestingQr"
        :label="$t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.REQUEST_QR_BUTTON')"
        @click="requestQr()"
      />
    </div>

    <div
      v-if="showCodeField"
      class="flex flex-col items-start gap-2"
    >
      <p v-if="prompt.title" class="text-sm font-medium text-n-slate-12">
        {{ prompt.title }}
      </p>
      <p
        v-for="line in promptLines"
        :key="line"
        class="text-sm text-n-slate-11"
      >
        {{ line }}
      </p>
      <NextButton
        v-if="state === 'verify'"
        solid
        blue
        type="button"
        :is-loading="isSendingTap"
        :label="
          $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.SEND_EMAIL_CODE_BUTTON')
        "
        @click="sendEmailCode()"
      />
      <label class="w-full max-w-xs">
        {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.CODE_LABEL') }}
        <input
          v-model="code"
          type="text"
          inputmode="numeric"
          autocomplete="one-time-code"
          :placeholder="
            $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.CODE_PLACEHOLDER')
          "
          @keyup.enter="submitCode()"
        />
      </label>
      <NextButton
        solid
        blue
        type="button"
        :is-loading="isSendingCode"
        :label="$t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.CODE_BUTTON')"
        @click="submitCode()"
      />
    </div>

    <div
      v-if="actionLog.length"
      class="flex flex-col items-start gap-1 w-full max-w-md px-3 py-2 text-sm border rounded-xl bg-n-slate-2 border-n-slate-6 text-n-slate-11"
    >
      <p class="font-medium text-n-slate-12">
        {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.LOG_TITLE') }}
      </p>
      <p v-for="entry in actionLog" :key="entry.time + entry.text">
        {{ entry.time }} — {{ entry.text }}
      </p>
    </div>

    <!-- O quebra-cabeça só aparece quando a imagem carrega de verdade:
      sem imagem não há o que arrastar; nesse caso fica só o erro com o
      botão de tentar de novo (abaixo) e o campo de código. -->
    <div
      v-if="showPuzzle && !puzzleLoadError"
      class="flex flex-col items-start gap-2"
    >
      <p class="text-sm font-medium text-n-slate-12">
        {{
          prompt.title ||
          $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.PUZZLE_TITLE')
        }}
      </p>
      <p
        v-for="line in promptLines"
        :key="line"
        class="text-sm text-n-slate-11"
      >
        {{ line }}
      </p>
      <p class="text-sm text-n-slate-11">
        {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.PUZZLE_HINT') }}
      </p>

      <div
        class="relative w-full max-w-md touch-none select-none"
        @pointerdown="onDragStart($event)"
        @pointermove="onDragMove($event)"
        @pointerup="onDragEnd($event)"
        @pointercancel="dragging = false"
      >
        <p
          v-if="!puzzleSrc"
          class="flex items-center justify-center w-full h-48 text-sm border rounded-xl border-n-slate-6 bg-n-solid-1 text-n-slate-11"
        >
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.PUZZLE_LOADING') }}
        </p>
        <img
          v-if="puzzleSrc"
          :src="puzzleSrc"
          :alt="$t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.PUZZLE_ALT')"
          class="w-full rounded-xl border border-n-slate-6 bg-n-solid-1"
          draggable="false"
          @load="puzzleLoadError = false"
          @error="puzzleLoadError = true"
        />
        <div
          v-if="dragging || isSendingTap"
          :style="markerStyle"
          class="absolute left-0 top-0 w-8 h-8 rounded-full border-2 border-n-blue-9 bg-n-blue-3/70 pointer-events-none"
        />
        <div
          v-if="isSendingTap"
          class="absolute inset-0 flex items-center justify-center rounded-xl bg-n-solid-1/60"
        >
          <span class="text-sm font-medium text-n-slate-12">
            {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.PUZZLE_SENDING') }}
          </span>
        </div>
      </div>
    </div>

    <div
      v-if="showPuzzle && puzzleLoadError"
      class="flex items-center justify-between gap-3 px-3 py-2 text-sm border rounded-xl bg-n-amber-3 border-n-amber-4 text-n-amber-11 w-full max-w-md"
    >
      <span>{{
        $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.PUZZLE_LOAD_ERROR')
      }}</span>
      <NextButton
        slate
        outline
        type="button"
        :label="$t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.PUZZLE_RETRY_BUTTON')"
        @click="retryPuzzleImage()"
      />
    </div>
  </div>
</template>
