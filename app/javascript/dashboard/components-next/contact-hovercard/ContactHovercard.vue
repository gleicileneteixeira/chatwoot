<script setup>
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import ContactAPI from 'dashboard/api/contacts';
import { fetchContactHovercard } from './contactHovercardCache';

// Cartãozinho do contato ao passar o mouse no nome: dados do contato,
// negócios abertos (etapa/valor), tarefas pendentes e atalhos para o
// contato e a conversa. Carrega sob demanda, com espera curta antes de
// abrir (passar o mouse de raspão não busca nada) e cache de 1 minuto.
//
// Celular sem hover não muda nada: sem mouse de verdade
// (hover + pointer fino) o cartão nunca abre e o toque continua sendo
// o comportamento atual de quem chamou. O gatilho não rouba clique nem
// arraste: nada de preventDefault/stopPropagation aqui — quem já tinha
// link ou arraste continua igual; apertar o botão do mouse fecha o
// cartão para ele não ficar preso durante o arraste do card.
const props = defineProps({
  contactId: {
    type: [Number, String],
    default: null,
  },
  // Nome já conhecido por quem chamou: aparece na hora, enquanto o
  // resumo ainda carrega.
  contactName: {
    type: String,
    default: '',
  },
  // Conversa do atalho; sem ela, usa a conversa mais recente do contato.
  conversationDisplayId: {
    type: [Number, String],
    default: null,
  },
});

const { t } = useI18n();
const route = useRoute();

const triggerRef = ref(null);
const popoverRef = ref(null);
const isOpen = ref(false);
const isLoading = ref(false);
const hasError = ref(false);
const data = ref(null);
const position = ref({
  left: 8,
  top: 8,
  width: 320,
  maxHeight: 480,
  above: false,
});

let showTimer = null;
let hideTimer = null;

const canHover = () =>
  typeof window !== 'undefined' &&
  window.matchMedia?.('(hover: hover) and (pointer: fine)').matches;

const contact = computed(() => data.value?.contact || {});
const openDeals = computed(() => data.value?.open_deals || []);
const pendingTasks = computed(() => data.value?.pending_tasks || []);
const extraDeals = computed(
  () => (data.value?.open_deals_count || 0) - openDeals.value.length
);
const extraTasks = computed(
  () => (data.value?.pending_tasks_count || 0) - pendingTasks.value.length
);
const locationLabel = computed(() =>
  [contact.value.city, contact.value.country].filter(Boolean).join(', ')
);
const conversationId = computed(
  () =>
    props.conversationDisplayId ||
    data.value?.latest_conversation_display_id
);

const formatAmount = cents =>
  new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format((cents || 0) / 100);

const formatDateTime = value =>
  value ? new Date(value).toLocaleString('pt-BR') : '';

const clearTimers = () => {
  if (showTimer) clearTimeout(showTimer);
  if (hideTimer) clearTimeout(hideTimer);
  showTimer = null;
  hideTimer = null;
};

const placePopover = () => {
  const rect = triggerRef.value?.getBoundingClientRect();
  if (!rect) return;
  const margin = 8;
  const gap = 8;
  const width = Math.min(320, window.innerWidth - margin * 2);
  const left = Math.max(
    margin,
    Math.min(rect.left, window.innerWidth - width - margin)
  );
  // A altura máxima sai do espaço real até a beirada da tela, não de
  // uma estimativa fixa: antes o cartão podia crescer (conteúdo que
  // carrega depois) além do espaço embaixo e vazar para fora, mesmo
  // com a rolagem interna. Agora ele nunca passa da tela — o que não
  // couber rola dentro dele.
  const desiredHeight = Math.min(480, window.innerHeight * 0.7);
  const spaceBelow = window.innerHeight - rect.bottom - gap - margin;
  const spaceAbove = rect.top - gap - margin;
  const above = spaceBelow < desiredHeight && spaceAbove > spaceBelow;
  const available = above ? spaceAbove : spaceBelow;
  if (available < 160) {
    // Janela muito baixinha: gruda no topo ocupando a altura da tela.
    position.value = {
      left,
      width,
      above: false,
      top: margin,
      maxHeight: window.innerHeight - margin * 2,
    };
    return;
  }
  position.value = {
    left,
    width,
    above,
    top: above ? rect.top - gap : rect.bottom + gap,
    maxHeight: Math.min(desiredHeight, available),
  };
};

const close = () => {
  clearTimers();
  isOpen.value = false;
  window.removeEventListener('scroll', onScrollOrResize, true);
  window.removeEventListener('resize', onScrollOrResize);
};

// Rolar a página com o cartão aberto fecha (ele é fixo na tela e
// ficaria longe do nome); rolar dentro do próprio cartão, não.
const onScrollOrResize = event => {
  if (event?.target && popoverRef.value?.contains(event.target)) return;
  close();
};

const load = async () => {
  if (data.value || isLoading.value) return;
  isLoading.value = true;
  hasError.value = false;
  try {
    const response = await fetchContactHovercard(props.contactId, id =>
      ContactAPI.hovercard(id)
    );
    data.value = response.data;
  } catch {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const open = () => {
  placePopover();
  isOpen.value = true;
  window.addEventListener('scroll', onScrollOrResize, true);
  window.addEventListener('resize', onScrollOrResize);
  load();
};

const scheduleOpen = event => {
  if (!props.contactId || !canHover()) return;
  // Mouse apertado = arrastando o card: não abre no meio do arraste.
  if (event?.buttons) return;
  if (hideTimer) clearTimeout(hideTimer);
  hideTimer = null;
  if (isOpen.value || showTimer) return;
  showTimer = setTimeout(() => {
    showTimer = null;
    open();
  }, 350);
};

const scheduleClose = () => {
  if (showTimer) clearTimeout(showTimer);
  showTimer = null;
  if (!isOpen.value || hideTimer) return;
  // Folga curta para o mouse chegar do nome até o cartão e clicar nos
  // atalhos sem ele sumir no caminho.
  hideTimer = setTimeout(close, 200);
};

const cancelClose = () => {
  if (hideTimer) clearTimeout(hideTimer);
  hideTimer = null;
};

const onFocusOut = event => {
  const next = event.relatedTarget;
  const inside =
    next &&
    (triggerRef.value?.contains(next) || popoverRef.value?.contains(next));
  if (inside) return;
  scheduleClose();
};

// Lista reciclada troca o contato do mesmo componente: fecha e limpa
// para nunca mostrar o resumo do contato anterior.
watch(
  () => props.contactId,
  () => {
    close();
    data.value = null;
    hasError.value = false;
  }
);

onBeforeUnmount(close);
</script>

<template>
  <span
    ref="triggerRef"
    class="inline-flex min-w-0 max-w-full"
    @mouseenter="scheduleOpen"
    @mouseleave="scheduleClose"
    @focusin="scheduleOpen"
    @focusout="onFocusOut"
    @mousedown="close"
    @keydown.esc="close"
  >
    <slot />
    <Teleport to="body">
      <div
        v-if="isOpen"
        ref="popoverRef"
        role="group"
        :aria-label="contact.name || contactName"
        class="fixed z-[100] overflow-y-auto overscroll-contain rounded-2xl border border-n-weak bg-n-solid-1 p-3.5 shadow-xl"
        :style="{
          left: `${position.left}px`,
          top: `${position.top}px`,
          width: `${position.width}px`,
          maxHeight: `${position.maxHeight}px`,
          transform: position.above ? 'translateY(-100%)' : undefined,
        }"
        @mouseenter="cancelClose"
        @mouseleave="scheduleClose"
        @focusin="cancelClose"
        @focusout="onFocusOut"
        @click.stop="close"
        @mousedown.stop
        @pointerdown.stop
        @touchstart.stop
        @keydown.esc="close"
      >
        <div class="flex items-start gap-2.5">
          <!-- Sem foto e sem iniciais, como no card do negócio. -->
          <span
            class="flex size-9 shrink-0 items-center justify-center rounded-full bg-sky-100 text-sky-700 dark:bg-sky-900/60 dark:text-sky-200"
          >
            <span class="i-lucide-user-round text-lg" />
          </span>
          <div class="min-w-0 flex-1">
            <p
              class="truncate text-sm font-bold text-n-slate-12"
            >
              {{ contact.name || contactName || '…' }}
            </p>
            <p
              v-if="locationLabel || contact.company_name"
              class="truncate text-xs text-n-slate-11"
            >
              {{ [contact.company_name, locationLabel].filter(Boolean).join(' · ') }}
            </p>
          </div>
        </div>

        <p
          v-if="isLoading"
          class="mt-3 text-xs text-n-slate-11"
        >
          {{ t('KANBAN.HOVERCARD_LOADING') }}
        </p>
        <p v-else-if="hasError" class="mt-3 text-xs text-red-600 dark:text-red-400">
          {{ t('KANBAN.HOVERCARD_ERROR') }}
        </p>
        <template v-else-if="data">
          <div
            v-if="contact.phone_number || contact.email"
            class="mt-2.5 flex flex-col gap-1 text-xs text-n-slate-11"
          >
            <span
              v-if="contact.phone_number"
              class="flex items-center gap-1.5"
            >
              <span class="i-lucide-phone shrink-0 text-sm text-sky-500" />
              <span class="truncate">{{ contact.phone_number }}</span>
            </span>
            <span v-if="contact.email" class="flex items-center gap-1.5">
              <span class="i-lucide-mail shrink-0 text-sm text-sky-500" />
              <span class="truncate">{{ contact.email }}</span>
            </span>
          </div>

          <h5
            class="mt-3 flex items-center gap-1.5 text-xs font-bold uppercase tracking-wide text-violet-700 dark:text-violet-300"
          >
            <span class="i-lucide-kanban-square text-sm" />
            {{ t('KANBAN.HOVERCARD_OPEN_DEALS') }}
            <span
              v-if="data.open_deals_count"
              class="rounded-full bg-violet-100 px-1.5 text-[11px] font-bold text-violet-800 dark:bg-violet-900/60 dark:text-violet-200"
            >
              {{ data.open_deals_count }}
            </span>
          </h5>
          <p
            v-if="!openDeals.length"
            class="mt-1 text-xs text-n-slate-11"
          >
            {{ t('KANBAN.HOVERCARD_NO_OPEN_DEALS') }}
          </p>
          <ul v-else class="mt-1.5 flex flex-col gap-1.5">
            <li
              v-for="deal in openDeals"
              :key="deal.id"
              class="rounded-lg border border-n-weak bg-n-solid-2 px-2.5 py-1.5"
            >
              <span class="flex items-baseline justify-between gap-2">
                <span
                  class="min-w-0 truncate text-xs font-semibold text-n-slate-12"
                >
                  {{ deal.name }}
                </span>
                <span
                  v-if="deal.amount_in_cents"
                  class="shrink-0 text-xs font-bold text-n-teal-11"
                >
                  {{ formatAmount(deal.amount_in_cents) }}
                </span>
              </span>
              <span
                v-if="deal.stage_name || deal.pipeline_name"
                class="mt-0.5 block truncate text-[11px] text-n-slate-11"
              >
                {{ [deal.stage_name, deal.pipeline_name].filter(Boolean).join(' · ') }}
              </span>
            </li>
          </ul>
          <p
            v-if="extraDeals > 0"
            class="mt-1 text-[11px] text-n-slate-11"
          >
            {{ t('KANBAN.HOVERCARD_MORE', { count: extraDeals }) }}
          </p>

          <h5
            class="mt-3 flex items-center gap-1.5 text-xs font-bold uppercase tracking-wide text-amber-700 dark:text-amber-300"
          >
            <span class="i-lucide-calendar-clock text-sm" />
            {{ t('KANBAN.HOVERCARD_PENDING_TASKS') }}
            <span
              v-if="data.pending_tasks_count"
              class="rounded-full bg-amber-100 px-1.5 text-[11px] font-bold text-amber-800 dark:bg-amber-900/60 dark:text-amber-200"
            >
              {{ data.pending_tasks_count }}
            </span>
          </h5>
          <p
            v-if="!pendingTasks.length"
            class="mt-1 text-xs text-n-slate-11"
          >
            {{ t('KANBAN.HOVERCARD_NO_PENDING_TASKS') }}
          </p>
          <ul v-else class="mt-1.5 flex flex-col gap-1.5">
            <li
              v-for="task in pendingTasks"
              :key="task.id"
              class="rounded-lg border border-n-weak bg-n-solid-2 px-2.5 py-1.5"
            >
              <span class="flex items-baseline justify-between gap-2">
                <span
                  class="min-w-0 truncate text-xs font-semibold text-n-slate-12"
                >
                  {{ task.title }}
                </span>
                <span
                  v-if="task.overdue"
                  class="shrink-0 rounded-full bg-red-100 px-1.5 text-[11px] font-bold text-red-700 dark:bg-red-900/60 dark:text-red-200"
                >
                  {{ t('KANBAN.HOVERCARD_OVERDUE') }}
                </span>
              </span>
              <span
                v-if="task.scheduled_at || task.deal_name"
                class="mt-0.5 block truncate text-[11px] text-n-slate-11"
              >
                {{
                  [formatDateTime(task.scheduled_at), task.deal_name]
                    .filter(Boolean)
                    .join(' · ')
                }}
              </span>
            </li>
          </ul>
          <p
            v-if="extraTasks > 0"
            class="mt-1 text-[11px] text-n-slate-11"
          >
            {{ t('KANBAN.HOVERCARD_MORE', { count: extraTasks }) }}
          </p>
        </template>

        <div class="mt-3 flex gap-1.5 border-t border-n-weak pt-2.5">
          <router-link
            v-if="route.params.accountId && contactId"
            :to="{
              name: 'contacts_edit',
              params: { accountId: route.params.accountId, contactId },
            }"
            class="inline-flex min-h-9 flex-1 items-center justify-center gap-1.5 rounded-full bg-sky-100 px-3 text-xs font-semibold text-sky-800 hover:bg-sky-200 dark:bg-sky-900/60 dark:text-sky-200 dark:hover:bg-sky-900"
            @click="close"
          >
            <span class="i-lucide-user-round text-sm" />
            {{ t('KANBAN.OPEN_CONTACT') }}
          </router-link>
          <router-link
            v-if="conversationId"
            :to="{
              name: 'inbox_conversation',
              params: { conversation_id: conversationId },
            }"
            class="inline-flex min-h-9 flex-1 items-center justify-center gap-1.5 rounded-full bg-woot-500 px-3 text-xs font-semibold text-white hover:bg-woot-600"
            @click="close"
          >
            <span class="i-lucide-message-circle text-sm" />
            {{ t('KANBAN.OPEN_CONVERSATION') }}
          </router-link>
        </div>
      </div>
    </Teleport>
  </span>
</template>
