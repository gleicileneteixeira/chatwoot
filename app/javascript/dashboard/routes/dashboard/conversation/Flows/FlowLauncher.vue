<script setup>
import { onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ConversationFlowsAPI from 'dashboard/api/conversationFlows';

import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

// Chamar um fluxo de automação no meio da conversa, igual macro:
// lista os fluxos ativos desta caixa, clica e dispara na conversa.
// Sucesso e erro aparecem na tela (nada de girar em silêncio) e o
// registro fica na conversa como nota privada.
const props = defineProps({
  conversationId: {
    type: [Number, String],
    required: true,
  },
});

const emit = defineEmits(['executed']);

const { t } = useI18n();

const flows = ref([]);
const isFetching = ref(false);
const loadError = ref('');
const executingId = ref(null);
const lastResult = ref(null);

const fetchFlows = async () => {
  isFetching.value = true;
  loadError.value = '';
  try {
    const { data } = await ConversationFlowsAPI.available(
      props.conversationId
    );
    flows.value = data.payload || [];
  } catch (error) {
    flows.value = [];
    loadError.value = t('CONVERSATION_FLOW.LAUNCHER.LOAD_ERROR');
  } finally {
    isFetching.value = false;
  }
};

const errorMessage = error => {
  const code = error?.response?.data?.error;
  const known = [
    'already_running',
    'rate_limited',
    'flow_inactive',
    'flow_other_inbox',
    'conversation_not_found',
  ];
  if (known.includes(code)) {
    return t(`CONVERSATION_FLOW.LAUNCHER.ERRORS.${code.toUpperCase()}`);
  }
  return (
    error?.response?.data?.detail ||
    t('CONVERSATION_FLOW.LAUNCHER.ERRORS.EXECUTE_FAILED')
  );
};

const executeFlow = async flow => {
  if (executingId.value) return;
  executingId.value = flow.id;
  lastResult.value = null;
  try {
    const { data } = await ConversationFlowsAPI.execute(
      flow.id,
      props.conversationId
    );
    const { status } = data.payload || {};
    if (status === 'failed') {
      lastResult.value = {
        ok: false,
        text: t('CONVERSATION_FLOW.LAUNCHER.FAILED', { name: flow.name }),
      };
      useAlert(lastResult.value.text);
    } else {
      lastResult.value = {
        ok: true,
        text: t(
          status === 'waiting'
            ? 'CONVERSATION_FLOW.LAUNCHER.STARTED_WAITING'
            : 'CONVERSATION_FLOW.LAUNCHER.STARTED',
          { name: flow.name }
        ),
      };
      useAlert(lastResult.value.text);
    }
    emit('executed', data.payload);
  } catch (error) {
    lastResult.value = { ok: false, text: errorMessage(error) };
    useAlert(lastResult.value.text);
  } finally {
    executingId.value = null;
  }
};

onMounted(fetchFlows);
watch(() => props.conversationId, fetchFlows);
</script>

<template>
  <div class="p-1">
    <div
      v-if="isFetching"
      class="flex items-center gap-2 justify-center p-4 text-n-slate-12"
    >
      <span class="text-sm">
        {{ $t('CONVERSATION_FLOW.LAUNCHER.LOADING') }}
      </span>
      <Spinner class="size-5" />
    </div>
    <div v-else-if="loadError" class="p-3">
      <p class="text-sm text-red-600 dark:text-red-400">{{ loadError }}</p>
      <NextButton
        faded
        xs
        icon="i-lucide-rotate-cw"
        class="mt-2"
        :label="$t('CONVERSATION_FLOW.LAUNCHER.RETRY')"
        @click="fetchFlows"
      />
    </div>
    <p
      v-else-if="!flows.length"
      class="p-3 text-sm text-n-slate-11"
    >
      {{ $t('CONVERSATION_FLOW.LAUNCHER.EMPTY') }}
    </p>
    <ul v-else class="max-h-72 overflow-y-auto">
      <li
        v-for="flow in flows"
        :key="flow.id"
        class="flex items-center justify-between gap-2 leading-4 rounded-md min-h-10 pl-3 pr-2 py-1"
      >
        <span class="min-w-0">
          <span
            class="block overflow-hidden whitespace-nowrap text-ellipsis font-medium text-n-slate-12"
          >
            {{ flow.name }}
          </span>
          <span class="block text-xs text-n-slate-11">
            {{
              $t(
                `CONVERSATION_FLOW.TRIGGERS.${flow.trigger_type.toUpperCase()}`
              )
            }}
          </span>
        </span>
        <NextButton
          v-tooltip.left-start="$t('CONVERSATION_FLOW.LAUNCHER.EXECUTE')"
          icon="i-lucide-play"
          slate
          faded
          xs
          class="shrink-0"
          :is-loading="executingId === flow.id"
          :disabled="!!executingId"
          @click="executeFlow(flow)"
        />
      </li>
    </ul>
    <p
      v-if="lastResult"
      class="px-3 py-2 text-sm"
      :class="
        lastResult.ok
          ? 'text-emerald-700 dark:text-emerald-400'
          : 'text-red-600 dark:text-red-400'
      "
    >
      {{ lastResult.text }}
    </p>
  </div>
</template>
