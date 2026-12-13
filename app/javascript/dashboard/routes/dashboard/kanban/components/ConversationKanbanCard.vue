<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { dynamicTime, shortTimestamp } from 'shared/helpers/timeHelper';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import ContactHovercard from 'dashboard/components-next/contact-hovercard/ContactHovercard.vue';
import ConversationQuickReplyBar from './ConversationQuickReplyBar.vue';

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
  // Faixinha pastel no topo do card, na cor da coluna, marcando o
  // ponto de arrastar: classe para coluna fixa, estilo para coluna
  // criada por ela (a cor é dado guardado, não classe).
  dragStripClass: {
    type: String,
    default: 'bg-violet-100 border-violet-200',
  },
  dragStripStyle: {
    type: Object,
    default: null,
  },
});

const emit = defineEmits([
  'open',
  'toggle-select',
  'long-press',
  'conversation-updated',
]);

const { t } = useI18n();

const sender = computed(() => props.conversation.meta?.sender || {});
const contactName = computed(() => sender.value.name || '');
// Prévia é a última mensagem de verdade (recebida ou enviada),
// nunca registro de atividade ("visualizada por", "marcada como
// pendente/resolvida"). O payload traz last_non_activity_message;
// messages[0] só serve se não for atividade (message_type 2).
const lastMessage = computed(() => {
  const conversation = props.conversation;
  if (conversation.last_non_activity_message?.content) {
    return conversation.last_non_activity_message.content;
  }
  const last = conversation.messages?.[0];
  return last && last.message_type !== 2 ? last.content || '' : '';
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

// Clicar no corpo do card abre a janela suspensa, sempre. Quem separa
// clique de arraste é o quadro: o arrastar só começa depois de uma
// esperinha com o botão apertado (delay do Draggable), então um clique
// normal — mesmo lento ou com a deriva natural do trackpad — não vira
// arraste e o clique chega aqui. Depois de um arraste de verdade, o
// quadro ignora o clique que vem colado no soltar. A guarda antiga
// rejeitava clique com deriva maior que 14px e clique segurado por
// mais de 650ms (virava seleção sem ela perceber), e a janela não
// abria no uso real.
//
// Toque longo continua existindo só no toque (celular): segurar o card
// entra no modo de seleção e o clique que vem ao soltar é ignorado
// uma vez. Com mouse, segurar é só um clique lento: abre.
const LONG_PRESS_MS = 650;
const LONG_PRESS_MAX_MOVE_PX = 12;
let longPressTimer = null;
let longPressStart = null;
let suppressNextClick = false;

const cancelLongPress = () => {
  if (longPressTimer) clearTimeout(longPressTimer);
  longPressTimer = null;
  longPressStart = null;
};
const onCardPointerDown = event => {
  cancelLongPress();
  if (event.pointerType === 'mouse') return;
  longPressStart = { x: event.clientX, y: event.clientY };
  longPressTimer = setTimeout(() => {
    longPressTimer = null;
    suppressNextClick = true;
    emit('long-press', props.conversation);
  }, LONG_PRESS_MS);
};
const onCardPointerMove = event => {
  if (!longPressStart) return;
  const moved = Math.hypot(
    event.clientX - longPressStart.x,
    event.clientY - longPressStart.y
  );
  if (moved > LONG_PRESS_MAX_MOVE_PX) cancelLongPress();
};
const openOnClick = () => {
  cancelLongPress();
  if (suppressNextClick) {
    suppressNextClick = false;
    return;
  }
  emit('open', props.conversation);
};
// Caminho extra que ela sugeriu: dois cliques no card também abrem a
// janela flutuante. Não substitui nada — arrastar pelo nome, clicar
// na mensagem e o "Ler mais" continuam como estão. Só não vale em
// cima de botão/campo (resposta rápida, balão, quadradinho) nem no
// modo de seleção, para não abrir por engano escrevendo.
const openOnDoubleClick = event => {
  if (props.selectionMode) return;
  if (event.target.closest('button, input, textarea, a, .leads-no-drag')) {
    return;
  }
  cancelLongPress();
  suppressNextClick = false;
  emit('open', props.conversation);
};
</script>

<template>
  <div
    role="button"
    tabindex="0"
    class="cursor-pointer rounded-lg border border-slate-200 bg-white p-3 shadow-sm transition hover:shadow-md dark:border-slate-700 dark:bg-slate-800"
    :class="selected ? 'ring-2 ring-violet-400 dark:ring-violet-500' : ''"
    @pointerdown="onCardPointerDown"
    @pointermove="onCardPointerMove"
    @pointerup="cancelLongPress"
    @pointercancel="cancelLongPress"
    @click="openOnClick"
    @dblclick="openOnDoubleClick"
    @keydown.enter="emit('open', conversation)"
  >
    <!-- Cabeçalho com o nome é a área de arrastar (handle do quadro):
      segurar aqui e arrastar move o card; clicar na mensagem ou no
      "Ler mais" abre a janela flutuante, sem arrastar. A faixinha
      pastel na cor da coluna separa esse ponto do resto do card,
      igual a mensagem tem a parte clarinha dela, e a letra fica
      escura e legível nos dois temas. -->
    <div
      class="card-drag-handle -mx-3 -mt-3 flex cursor-grab items-start gap-2 rounded-t-lg border-b px-3 py-2.5 active:cursor-grabbing"
      :class="dragStripClass"
      :style="dragStripStyle"
      :title="t('KANBAN.DRAG_BY_NAME')"
    >
      <span
        aria-hidden="true"
        class="i-lucide-grip-vertical mt-2.5 size-4 shrink-0 text-slate-500"
      />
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
        card do negócio. -->
      <Avatar
        v-if="sender.thumbnail"
        :name="contactName"
        :src="sender.thumbnail"
        :size="40"
        rounded-full
      />
      <div class="min-w-0 flex-1">
        <div class="flex items-center justify-between gap-2">
          <h4
            class="min-w-0 truncate text-sm font-semibold text-slate-900"
          >
            <ContactHovercard
              :contact-id="sender.id"
              :contact-name="contactName"
              :conversation-display-id="conversation.id"
            >
              <span class="truncate">{{ contactName }}</span>
            </ContactHovercard>
          </h4>
          <div class="flex shrink-0 items-center gap-1.5">
            <!-- Abrir e responder sem depender do clique no card inteiro:
              o arrastar não rouba este botão. -->
            <button
              type="button"
              class="leads-no-drag flex size-9 items-center justify-center rounded-lg text-violet-600 transition hover:bg-white/60"
              :aria-label="t('KANBAN.OPEN_CONVERSATION')"
              :title="t('KANBAN.OPEN_CONVERSATION')"
              @pointerdown.stop
              @mousedown.stop
              @touchstart.stop
              @click.stop="emit('open', conversation)"
            >
              <span class="i-lucide-message-circle text-lg" />
            </button>
            <span
              v-if="(conversation.unread_count || 0) > 0"
              class="flex h-5 min-w-5 items-center justify-center rounded-full bg-green-500 px-1.5 text-xs font-semibold text-white"
            >
              {{ conversation.unread_count }}
            </span>
            <span class="text-xs text-slate-500">
              {{ lastActivityAt }}
            </span>
          </div>
        </div>
        <div
          v-if="inboxLabel"
          class="mt-0.5 flex items-center gap-1 text-xs text-slate-600"
        >
          <ChannelIcon
            :inbox="channelInbox"
            use-brand-icon
            class="size-3.5 shrink-0 text-slate-600"
          />
          <span class="truncate">
            {{ t('KANBAN.CONVERSATION_KANBAN_FROM', { channel: inboxLabel }) }}
          </span>
        </div>
      </div>
    </div>
    <!-- Mensagem grande cresce para baixo, nunca para o lado: até 6
      linhas no card e, se for maior ainda, "Ler mais" abre a janela
      suspensa. Sem dica de mouse com a mensagem inteira: ela virava
      uma faixa horizontal gigante cobrindo a tela. -->
    <div
      v-if="lastMessage"
      class="mt-2.5 rounded-lg bg-slate-100 px-2.5 py-1.5 dark:bg-slate-700/60"
    >
      <p
        class="line-clamp-6 whitespace-pre-line break-words text-sm text-slate-600 dark:text-slate-300"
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
    <div
      v-if="(conversation.labels || []).length > 0"
      class="mt-2 flex flex-wrap items-center gap-1.5"
    >
      <!-- Cor da etiqueta vem do dado (cada etiqueta tem sua cor): não dá para ser classe Tailwind. -->
      <span
        v-for="label in visibleLabels"
        :key="label"
        class="max-w-28 truncate rounded-full px-2 py-0.5 text-xs font-medium text-white"
        :style="{ backgroundColor: labelColor(label) }"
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
      <span
        class="ml-auto text-xs text-slate-400 dark:text-slate-500"
      >
        {{ assigneeName }}
      </span>
    </div>
    <p
      v-else
      class="mt-2 text-right text-xs text-slate-400 dark:text-slate-500"
    >
      {{ assigneeName }}
    </p>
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
