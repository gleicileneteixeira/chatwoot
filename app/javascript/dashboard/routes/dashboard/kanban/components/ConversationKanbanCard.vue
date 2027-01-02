<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { dynamicTime, shortTimestamp } from 'shared/helpers/timeHelper';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import ContactHovercard from 'dashboard/components-next/contact-hovercard/ContactHovercard.vue';
import ConversationCardRail from './ConversationCardRail.vue';
import ConversationQuickReplyBar from './ConversationQuickReplyBar.vue';
import CardAttributesMore from './CardAttributesMore.vue';
import CardNotes from './CardNotes.vue';
import { cardDueInfo, cardDueLabel, cardDueClass } from './cardDue';
import { readableTextColor } from './contrastText';

const props = defineProps({
  conversation: {
    type: Object,
    required: true,
  },
  inbox: {
    type: Object,
    default: null,
  },
  accountLabels: {
    type: Array,
    default: () => [],
  },
  selected: {
    type: Boolean,
    default: false,
  },
  selectionMode: {
    type: Boolean,
    default: false,
  },
  // Cor da coluna (hex): borda e cabeçalho claro do card.
  stageColor: {
    type: String,
    default: '',
  },
});

const cardBorderStyle = computed(() =>
  props.stageColor ? { borderLeftColor: props.stageColor } : undefined
);
// Cara do site: barrinha da etapa na esquerda, sem faixa clara.
// Só visual; campos/configuração do card intactos.
const cardHeaderStyle = computed(() => undefined);
const emit = defineEmits([
  'open',
  'toggle-select',
  'conversation-updated',
  'snooze',
  'deleted',
]);

const { t } = useI18n();
const store = useStore();

// Símbolo visível no card para encerrar/reabrir sem abrir a conversa:
// resolvida mostra reabrir, aberta/pendente/adiada mostra encerrar.
// Mesma ação da gavetinha e do topo de Conversas (toggleStatus); o
// quadro recebe o aviso e move o card de coluna sozinho.
const isResolved = computed(
  () => props.conversation.status === 'resolved'
);
const statusBusy = ref(false);
const toggleResolve = async () => {
  if (statusBusy.value) return;
  const status = isResolved.value ? 'open' : 'resolved';
  statusBusy.value = true;
  try {
    await store.dispatch('toggleStatus', {
      conversationId: props.conversation.id,
      status,
    });
    emit('conversation-updated', {
      id: props.conversation.id,
      status,
      lead_column_id: null,
      ...(status === 'resolved' ? { waiting_since: 0 } : {}),
    });
  } catch {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    statusBusy.value = false;
  }
};

const sender = computed(() => props.conversation.meta?.sender || {});
const contactName = computed(() => sender.value.name || '');
// Prévia é a última mensagem de verdade (recebida ou enviada),
// nunca registro de atividade ("visualizada por", "marcada como
// pendente/resolvida"). O payload traz last_non_activity_message;
// messages[0] só serve se não for atividade (message_type 2).
const lastMessage = computed(() => {
  const conversation = props.conversation;
  const message =
    conversation.last_non_activity_message ||
    (conversation.messages?.[0]?.message_type !== 2
      ? conversation.messages[0]
      : null);
  if (!message) return '';
  if (message.content) return message.content;
  // Última mensagem é mídia: prévia mostra o tipo em português
  // ("Mensagem de áudio"), igual à lista de Conversas.
  if (message.content_type === 'sticker') {
    return t('CHAT_LIST.ATTACHMENTS.sticker.CONTENT');
  }
  const fileType = message.attachments?.[0]?.file_type;
  if (!fileType) return '';
  const key = `CHAT_LIST.ATTACHMENTS.${fileType}.CONTENT`;
  const label = t(key);
  return label === key ? t('CHAT_LIST.ATTACHMENTS.file.CONTENT') : label;
});
// Mensagem grande cresce para baixo no card (a coluna não alarga):
// mostra até 6 linhas e, se passar disso, corta com "Ler mais", que
// abre a janela suspensa da conversa. A estimativa é pelo tamanho do
// texto e pelas quebras de linha dele.
const isLongMessage = computed(() => {
  const text = lastMessage.value;
  return text.length > 220 || text.split('\n').length > 6;
});
const assigneeName = computed(
  () =>
    props.conversation.meta?.assignee?.name ||
    t('KANBAN.CONVERSATION_KANBAN_NO_ASSIGNEE')
);
const lastActivityAt = computed(() => {
  const timestamp =
    props.conversation.timestamp || props.conversation.last_activity_at;
  return timestamp ? shortTimestamp(dynamicTime(timestamp)) : '';
});
// ChannelIcon precisa de um objeto caixa; quando a caixa não veio
// carregada, usa o canal da conversa (Channel::...). O ícone sai na cor
// da marca (WhatsApp verde, TikTok, etc.), igual ao Kommo.
const channelInbox = computed(
  () =>
    props.inbox ?? {
      channel_type: props.conversation.meta?.channel || '',
      tiktok_lite: props.conversation.meta?.tiktok_lite === true,
    }
);
// "de: WhatsApp" / "de: TikTok": o nome da caixa é o que a usuária
// reconhece, igual ao "from: Instagram" do Kommo.
const inboxLabel = computed(() => props.inbox?.name || '');
// Etiquetas da conversa (as do Chatwoot, já vêm no payload): chips
// compactos, no máximo 3 no card e o resto em "+N" com a lista no
// hover, para não poluir. Não existe etiqueta de contato nem de
// negócio hoje — só a da conversa.
const MAX_VISIBLE_LABELS = 3;
const visibleLabels = computed(() =>
  (props.conversation.labels || []).slice(0, MAX_VISIBLE_LABELS)
);
const hiddenLabels = computed(() =>
  (props.conversation.labels || []).slice(MAX_VISIBLE_LABELS)
);
const labelColor = title => {
  const found = (props.accountLabels || []).find(
    label => label.title === title
  );
  return found?.color || '#94a3b8';
};

// Selo minimalista do agendamento (adiado): reloginho + tempo curto
// ("1m", "1h", "Amanhã", "2d"), cor pela urgência, igual ao card de
// Negócios. Sem agendamento, nada aparece.
const snoozeInfo = computed(() =>
  props.conversation.snoozed_until
    ? cardDueInfo(props.conversation.snoozed_until)
    : null
);
const snoozeLabel = computed(() => cardDueLabel(snoozeInfo.value, t));
const snoozeClass = computed(() => cardDueClass(snoozeInfo.value?.state));
const snoozeTitle = computed(() => {
  if (!props.conversation.snoozed_until) return '';
  const when = new Date(props.conversation.snoozed_until).toLocaleString(
    'pt-BR',
    { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }
  );
  return `${t('KANBAN.CONVERSATION_KANBAN_SNOOZED')} · ${when}`;
});

// "Ver mais": atributos do contato recolhidos (fora da prévia) e
// expandidos no clique, pílulas clicáveis que copiam. Os dados já
// vêm no payload (meta.sender.custom_attributes).
const contactAttributeDefinitions = computed(
  () => store.getters['attributes/getContactAttributes'] || []
);
const attributeItems = computed(() =>
  Object.entries(sender.value?.custom_attributes || {})
    .filter(
      ([, value]) => value !== '' && value !== null && value !== undefined
    )
    .map(([key, value]) => {
      const definition = contactAttributeDefinitions.value.find(
        item => item.attributeKey === key
      );
      return {
        key: `contact-${key}`,
        label: definition?.attributeDisplayName || key,
        value: Array.isArray(value) ? value.join(', ') : String(value),
      };
    })
);

// Simples, como ela pediu: clicar no card (mensagem, "Ler mais" ou
// corpo) abre a janela flutuante. Arrastar é só pelo nome/cabeçalho
// (handle do quadro), então clique e arraste não se atrapalham e não
// precisa de guarda nenhuma aqui.
</script>

<template>
  <div
    role="button"
    tabindex="0"
    class="atto-kanban-card group relative cursor-pointer focus-within:z-30 rounded-xl border border-l-4 p-3 shadow-md transition hover:shadow-lg"
    :style="cardBorderStyle"
    :class="selected ? 'ring-2 ring-violet-400 dark:ring-violet-500' : ''"
    @click="emit('open', conversation)"
    @keydown.enter="emit('open', conversation)"
  >
    <!-- Cabeçalho com o nome é a área de arrastar (handle do quadro):
      segurar aqui e arrastar move o card; clicar na mensagem ou no
      "Ler mais" abre a janela flutuante, sem arrastar. -->
    <div
      class="card-drag-handle flex cursor-grab items-start gap-2 active:cursor-grabbing"
      :style="cardHeaderStyle"
      :title="t('KANBAN.DRAG_BY_NAME')"
    >
      <input
        v-if="selectionMode"
        type="checkbox"
        :checked="selected"
        class="leads-no-drag mt-2 h-4 w-4 shrink-0 cursor-pointer accent-violet-500"
        :aria-label="contactName"
        @pointerdown.stop
        @mousedown.stop
        @click.stop="emit('toggle-select', conversation)"
      />
      <!-- Sem foto não mostra nada: sem círculo e sem iniciais, como no
        card do negócio. O espaço da foto fica reservado (invisível)
        para nome e canal alinharem igual em todos os cards. -->
      <Avatar
        v-if="sender.thumbnail"
        :name="contactName"
        :src="sender.thumbnail"
        :size="32"
        rounded-full
        class="shrink-0"
      />
      <span v-else aria-hidden="true" class="size-8 shrink-0" />
      <div class="min-w-0 flex-1">
        <div class="flex min-h-9 items-center justify-between gap-2">
          <h4
            class="atto-kanban-card-name min-w-0 break-words text-sm leading-tight"
          >
            <ContactHovercard
              :contact-id="sender.id"
              :contact-name="contactName"
              :conversation-display-id="conversation.id"
            >
              <span class="break-words">{{ contactName }}</span>
            </ContactHovercard>
          </h4>
          <div class="flex shrink-0 items-center gap-1.5">
            <!-- Notas do contato: mesma nota de Conversas/Negócios. -->
            <CardNotes :contact-id="sender.id" />
            <!-- Encerrar/reabrir direto do card, sem abrir a conversa:
              mesmo tamanho do botão de abrir, sem altura nova no card.
              O arrastar não rouba este botão. -->
            <button
              type="button"
              class="leads-no-drag flex size-9 items-center justify-center rounded-lg text-green-500 transition hover:bg-green-100 disabled:opacity-50 dark:text-green-400 dark:hover:bg-green-500/20"
              :disabled="statusBusy"
              :aria-label="
                t(
                  isResolved
                    ? 'CONVERSATION.HEADER.REOPEN_ACTION'
                    : 'CONVERSATION.HEADER.RESOLVE_ACTION'
                )
              "
              :title="
                t(
                  isResolved
                    ? 'CONVERSATION.HEADER.REOPEN_ACTION'
                    : 'CONVERSATION.HEADER.RESOLVE_ACTION'
                )
              "
              @pointerdown.stop
              @mousedown.stop
              @touchstart.stop
              @click.stop="toggleResolve"
            >
              <span
                :class="
                  isResolved
                    ? 'i-lucide-rotate-ccw text-lg'
                    : 'i-lucide-circle-check text-lg'
                "
              />
            </button>
            <!-- Abrir e responder sem depender do clique no card inteiro:
              o arrastar não rouba este botão. -->
            <button
              type="button"
              class="leads-no-drag flex size-9 items-center justify-center rounded-lg text-violet-500 transition hover:bg-violet-100 dark:text-violet-300 dark:hover:bg-violet-500/20"
              :aria-label="t('KANBAN.OPEN_CONVERSATION')"
              :title="t('KANBAN.OPEN_CONVERSATION')"
              @pointerdown.stop
              @mousedown.stop
              @touchstart.stop
              @click.stop="emit('open', conversation)"
            >
              <span class="i-lucide-message-circle text-lg" />
            </button>
            <!-- Espaço do selo e da hora fixos: com ou sem não lidas,
              os botões e a hora ficam no mesmo lugar em todo card. -->
            <span class="flex w-6 shrink-0 items-center justify-center">
              <span
                v-if="(conversation.unread_count || 0) > 0"
                class="flex h-5 min-w-5 items-center justify-center rounded-full bg-green-700 px-1.5 text-xs font-semibold text-white"
              >
                {{ conversation.unread_count }}
              </span>
            </span>
            <span
              class="w-8 shrink-0 text-right text-xs tabular-nums text-n-slate-11"
            >
              {{ lastActivityAt }}
            </span>
          </div>
        </div>
        <!-- Linha do canal com altura fixa: sem nome de caixa ela fica
          vazia, mas a mensagem começa na mesma altura em todo card. -->
        <div
          class="flex min-h-4 items-center gap-1 text-xs leading-tight text-n-slate-11"
        >
          <template v-if="inboxLabel">
            <ChannelIcon
              :inbox="channelInbox"
              use-brand-icon
              class="size-4 shrink-0 text-n-slate-11"
            />
            <span class="truncate">
              {{
                t('KANBAN.CONVERSATION_KANBAN_FROM', { channel: inboxLabel })
              }}
            </span>
          </template>
        </div>
      </div>
    </div>
    <!-- Mensagem grande cresce para baixo, nunca para o lado: até 6
      linhas no card e, se for maior ainda, "Ler mais" abre a janela
      suspensa. Sem dica de mouse com a mensagem inteira: ela virava
      uma faixa horizontal gigante cobrindo a tela. -->
    <div
      v-if="lastMessage"
      class="mt-2 rounded-lg bg-slate-50 px-2 py-1 dark:bg-white/5"
    >
      <!-- Altura mínima de 2 linhas: mensagem curta não encolhe o
        card; a longa continua crescendo até 6 linhas com Ler mais. -->
      <p
        class="line-clamp-6 min-h-10 whitespace-pre-line break-words text-sm text-slate-600 dark:text-slate-300"
      >
        {{ lastMessage }}
      </p>
      <button
        v-if="isLongMessage"
        type="button"
        class="leads-no-drag mt-1 flex min-h-9 items-center gap-1 text-sm font-semibold text-violet-600 hover:underline dark:text-violet-300"
        @pointerdown.stop
        @mousedown.stop
        @touchstart.stop
        @click.stop="emit('open', conversation)"
      >
        {{ t('KANBAN.READ_MORE_MESSAGE') }}
        <span class="i-lucide-chevron-down text-base" />
      </button>
    </div>
    <!-- Rodapé único com altura fixa: com ou sem etiqueta, o
      responsável fica no mesmo lugar e o card não muda de altura. -->
    <div class="mt-1.5 flex min-h-6 flex-wrap items-center gap-1.5">
      <!-- Cor da etiqueta vem do dado (cada etiqueta tem sua cor): não dá para ser classe Tailwind. -->
      <span
        v-for="label in visibleLabels"
        :key="label"
        class="max-w-28 truncate rounded-full px-2 py-0.5 text-xs font-medium"
        :style="{
          backgroundColor: labelColor(label),
          color: readableTextColor(labelColor(label)),
        }"
      >
        {{ label }}
      </span>
      <span
        v-if="hiddenLabels.length > 0"
        v-tooltip.top="{
          content: hiddenLabels.join(', '),
          delay: { show: 500, hide: 0 },
        }"
        class="rounded-full bg-slate-200 px-2 py-0.5 text-xs font-medium text-slate-600 dark:bg-slate-700 dark:text-slate-300"
      >
        +{{ hiddenLabels.length }}
      </span>
      <span class="ml-auto text-xs text-n-slate-11">
        {{ assigneeName }}
      </span>
    </div>

    <!-- Agendamento + atributos: símbolos minimalistas, só quando há
      o que mostrar (sem agendamento/atributo, nada aparece). -->
    <div v-if="snoozeInfo" class="mt-1.5 flex justify-end">
      <span
        class="flex items-center gap-1 rounded-md px-2 py-1 text-xs font-medium"
        :class="snoozeClass"
        :title="snoozeTitle"
      >
        <span class="i-lucide-clock shrink-0 text-sm" />
        <span class="shrink-0">{{ snoozeLabel }}</span>
      </span>
    </div>
    <CardAttributesMore :items="attributeItems" />

    <ConversationCardRail
      v-if="!selectionMode"
      lead-context
      :conversation="conversation"
      :account-labels="accountLabels"
      @conversation-updated="emit('conversation-updated', $event)"
      @snooze="emit('snooze', $event)"
      @deleted="emit('deleted', $event)"
    />
    <!-- Resposta pequena direto do card, sem abrir a janela. No modo
      de seleção ela some para não roubar o toque de selecionar. -->
    <ConversationQuickReplyBar
      v-if="!selectionMode"
      :conversation="conversation"
      :inbox="inbox"
      @conversation-updated="emit('conversation-updated', $event)"
    />
  </div>
</template>

<style scoped>
/* atto-kanban-site-v46: card um fundo so, barrinha da etapa na
   esquerda, sem topo claro nem borda colorida em volta. */
.atto-kanban-card {
  background-color: #f8faff !important;
  border-top-color: #dbe3f5;
  border-right-color: #dbe3f5;
  border-bottom-color: #dbe3f5;
  border-left-width: 5px;
}
.atto-kanban-card-name {
  color: #0f172a;
  font-weight: 700;
}
:global(.dark) .atto-kanban-card {
  background-color: #1b2340 !important;
  border-top-color: rgba(255, 255, 255, 0.1);
  border-right-color: rgba(255, 255, 255, 0.1);
  border-bottom-color: rgba(255, 255, 255, 0.1);
}
:global(.dark) .atto-kanban-card-name {
  color: #ffffff;
}
:global(.dark) :global(.dark) .atto-kanban-card .text-n-slate-11 {
  color: #a8b3cf !important;
}
:global(.dark) .atto-kanban-card [class~='bg-slate-50'],
:global(.dark) .atto-kanban-card [class~='bg-slate-100'] {
  background-color: rgba(255, 255, 255, 0.08) !important;
  color: #e2e8f0 !important;
}
:global(.dark) .atto-kanban-card [class~='bg-red-100'] {
  background-color: rgba(127, 29, 29, 0.55) !important;
  color: #fecaca !important;
}
:global(.dark) .atto-kanban-card [class~='bg-amber-100'] {
  background-color: rgba(120, 53, 15, 0.55) !important;
  color: #fde68a !important;
}
</style>
