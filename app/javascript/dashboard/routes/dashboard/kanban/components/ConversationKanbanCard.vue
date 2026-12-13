<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { dynamicTime, shortTimestamp } from 'shared/helpers/timeHelper';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';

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
});

const emit = defineEmits(['open', 'toggle-select', 'long-press']);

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

// O clique no card abre a conversa, mas um arraste não pode abrir: o
// Sortable do vuedraggable suprime o clique depois de arrastar no
// desktop, e no toque ele nem chega a disparar sem o delay do Draggable
// (o quadro já usa :delay 200 só no toque). A guarda aqui é a segunda
// camada: só abre quando o ponteiro quase não se moveu e não ficou
// pressionado, ou seja, foi um toque/clique de verdade, não um arraste.
const pointerStart = ref(null);
const lastPointer = ref({ x: 0, y: 0 });
const recordPointerStart = event => {
  pointerStart.value = {
    x: event.clientX,
    y: event.clientY,
    time: Date.now(),
  };
  lastPointer.value = { x: event.clientX, y: event.clientY };
};
const recordPointerMove = event => {
  lastPointer.value = { x: event.clientX, y: event.clientY };
};
const openIfClick = () => {
  const start = pointerStart.value;
  pointerStart.value = null;
  if (!start) {
    emit('open', props.conversation);
    return;
  }
  const moved =
    Math.abs(start.x - lastPointer.value.x) +
    Math.abs(start.y - lastPointer.value.y);
  const heldMs = Date.now() - start.time;
  // Segurar parado (toque longo) não abre: entra no modo de seleção.
  if (moved <= 8 && heldMs > 600) {
    emit('long-press', props.conversation);
    return;
  }
  if (moved <= 8 && heldMs <= 600) emit('open', props.conversation);
};
</script>

<template>
  <div
    role="button"
    tabindex="0"
    class="cursor-pointer rounded-lg border border-slate-200 bg-white p-3 shadow-sm transition hover:shadow-md dark:border-slate-700 dark:bg-slate-800"
    :class="selected ? 'ring-2 ring-violet-400 dark:ring-violet-500' : ''"
    @pointerdown="recordPointerStart"
    @pointermove="recordPointerMove"
    @click="openIfClick"
    @keydown.enter="emit('open', conversation)"
  >
    <div class="flex items-start gap-2.5">
      <input
        v-if="selectionMode"
        type="checkbox"
        :checked="selected"
        class="mt-2 h-4 w-4 shrink-0 cursor-pointer accent-violet-500"
        :aria-label="contactName"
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
            class="truncate text-sm font-semibold text-slate-900 dark:text-white"
          >
            {{ contactName }}
          </h4>
          <div class="flex shrink-0 items-center gap-1.5">
            <span
              v-if="(conversation.unread_count || 0) > 0"
              class="flex h-5 min-w-5 items-center justify-center rounded-full bg-green-500 px-1.5 text-xs font-semibold text-white"
            >
              {{ conversation.unread_count }}
            </span>
            <span class="text-xs text-slate-400 dark:text-slate-500">
              {{ lastActivityAt }}
            </span>
          </div>
        </div>
        <div
          v-if="inboxLabel"
          class="mt-0.5 flex items-center gap-1 text-xs text-slate-500 dark:text-slate-400"
        >
          <ChannelIcon
            :inbox="channelInbox"
            use-brand-icon
            class="size-3.5 shrink-0 text-slate-500 dark:text-slate-400"
          />
          <span class="truncate">
            {{ t('KANBAN.CONVERSATION_KANBAN_FROM', { channel: inboxLabel }) }}
          </span>
        </div>
      </div>
    </div>
    <!-- Parar o mouse mostra a última mensagem inteira (só ela, não o
      histórico) para ler sem abrir o card. No toque não aparece e não
      atrapalha o clique nem o toque longo de seleção. -->
    <p
      v-if="lastMessage"
      v-tooltip.top="{
        content: lastMessage,
        delay: { show: 500, hide: 0 },
      }"
      class="mt-2.5 line-clamp-2 rounded-lg bg-slate-100 px-2.5 py-1.5 text-sm text-slate-600 dark:bg-slate-700/60 dark:text-slate-300"
    >
      {{ lastMessage }}
    </p>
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
  </div>
</template>
