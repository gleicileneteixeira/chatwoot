<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useRoute, useRouter } from 'vue-router';
import { vOnClickOutside } from '@vueuse/components';
import { useAlert } from 'dashboard/composables';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ContactHovercard from 'dashboard/components-next/contact-hovercard/ContactHovercard.vue';
import CardActionRail from './CardActionRail.vue';
import CardAttributesMore from './CardAttributesMore.vue';
import CardNotes from './CardNotes.vue';
import { cardDueInfo, cardDueLabel, cardDueClass } from './cardDue';
import { canDeleteDeals } from 'dashboard/helper/agentPermissions';

const props = defineProps({
  deal: {
    type: Object,
    required: true,
  },
  cardDisplay: {
    type: Object,
    default: () => ({}),
  },
  customFieldDefinitions: {
    type: Array,
    default: () => [],
  },
  // Cor da etapa (hex) vinda do quadro: borda e cabeçalho claro do
  // card acompanham a coluna, igual à prévia aprovada.
  stageColor: {
    type: String,
    default: '',
  },
});

const emit = defineEmits([
  'open-tasks',
  'mark-as-won',
  'request-lost',
  'request-delete',
]);

const { t } = useI18n();
const store = useStore();
const route = useRoute();
const router = useRouter();

// Tudo é visível por padrão; a configuração do funil só desliga o que o
// usuário desmarcou (a chave ausente ou true mostra, false esconde).
const isVisible = key => props.cardDisplay[key] !== false;

const formatCustomFieldValue = definition => {
  const value = props.deal.custom_attributes?.[String(definition.id)];
  if (value === '' || value === null || value === undefined) return null;
  if (definition.field_type === 'currency') {
    return new Intl.NumberFormat('pt-BR', {
      style: 'currency',
      currency: 'BRL',
    }).format(Number(value) || 0);
  }
  if (definition.field_type === 'date') {
    return new Date(`${value}T00:00:00`).toLocaleDateString('pt-BR');
  }
  return String(value);
};

const visibleCustomFields = computed(() =>
  props.customFieldDefinitions
    .map(definition => ({
      id: definition.id,
      label: definition.name,
      value: formatCustomFieldValue(definition),
    }))
    .filter(
      field =>
        field.value !== null &&
        isVisible(`custom_field_${field.id}`)
    )
);

// "Ver mais" do card: campos do negócio + atributos do contato
// recolhidos (fora da prévia) e expandidos no clique, como pílulas
// clicáveis que copiam. Sem nada preenchido, nada aparece.
const contactAttributeDefinitions = computed(
  () => store.getters['attributes/getContactAttributes'] || []
);
const attributeItems = computed(() => {
  const fields = visibleCustomFields.value.map(field => ({
    key: `field-${field.id}`,
    label: field.label,
    value: field.value,
  }));
  const contactAttributes = Object.entries(
    props.deal.contact?.custom_attributes || {}
  )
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
    });
  return [...fields, ...contactAttributes];
});

// O balão da conversa mostra o ícone do canal na cor da marca (WhatsApp
// verde, TikTok, etc.), igual à lista de conversas; sem canal, o balão
// genérico de antes. ChannelIcon lê channel_type/medium da conversa.
const channelInbox = computed(() => props.deal.conversation ?? null);

const statusBadgeClass = computed(() => {
  if (props.deal.status === 'won') return 'bg-green-100 text-green-800 dark:bg-green-900/60 dark:text-green-200';
  if (props.deal.status === 'lost') return 'bg-red-100 text-red-800 dark:bg-red-900/60 dark:text-red-200';
  return 'bg-slate-100 text-slate-700 dark:bg-slate-700 dark:text-slate-200';
});

const statusLabel = computed(() => {
  if (props.deal.status === 'won') return t('KANBAN.STATUS_WON');
  if (props.deal.status === 'lost') return t('KANBAN.STATUS_LOST');
  return t('KANBAN.STATUS_OPEN');
});

const priorityClass = computed(() => {
  if (props.deal.priority_level === 'high') return 'text-red-600 dark:text-red-300';
  if (props.deal.priority_level === 'medium') return 'text-amber-600 dark:text-amber-300';
  if (props.deal.priority_level === 'low') return 'text-green-700 dark:text-green-300';
  return 'text-n-slate-11';
});

const priorityLabel = computed(() => {
  if (props.deal.priority_level === 'high') return t('KANBAN.PRIORITY_HIGH');
  if (props.deal.priority_level === 'medium')
    return t('KANBAN.PRIORITY_MEDIUM');
  if (props.deal.priority_level === 'low') return t('KANBAN.PRIORITY_LOW');
  return t('KANBAN.PRIORITY_NONE');
});

// Bandeira de prioridade clicável com menu, igual à referência do
// Woofed: baixa/média/alta/sem, direto no card, sem abrir a gaveta.
const priorityMenuOpen = ref(false);
const priorityBusy = ref(false);
const priorityOptions = [
  { value: 'low', labelKey: 'KANBAN.PRIORITY_LOW', dotClass: 'bg-green-500' },
  { value: 'medium', labelKey: 'KANBAN.PRIORITY_MEDIUM', dotClass: 'bg-amber-500' },
  { value: 'high', labelKey: 'KANBAN.PRIORITY_HIGH', dotClass: 'bg-red-500' },
  { value: 'none', labelKey: 'KANBAN.PRIORITY_NONE', dotClass: 'bg-slate-400' },
];

const setPriority = async value => {
  if (priorityBusy.value) return;
  if ((props.deal.priority_level || 'none') === value) {
    priorityMenuOpen.value = false;
    return;
  }
  priorityBusy.value = true;
  try {
    await store.dispatch('kanban/updateDeal', {
      id: props.deal.id,
      priority_level: value,
    });
    priorityMenuOpen.value = false;
  } catch {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    priorityBusy.value = false;
  }
};

// Contato do rodapé: clique vai para a página do contato (não só a
// conversa). Telefone/e-mail ficam discretos abaixo do nome, com
// copiar ao clicar, mesmo padrão dos campos personalizados.
const contactDetail = computed(
  () => props.deal.contact?.phone_number || props.deal.contact?.email || ''
);
// Contatos adicionais (opcionais) abaixo do principal, numa linha só:
// sem adicionais, o rodapé fica exatamente como antes.
const additionalContactNames = computed(() =>
  (props.deal.additional_contacts || [])
    .map(contact => contact.name)
    .filter(Boolean)
);
const additionalContactsLabel = computed(
  () => `+ ${additionalContactNames.value.join(', ')}`
);
const additionalContactsTitle = computed(
  () =>
    `${t('KANBAN.ADDITIONAL_CONTACTS')}: ${additionalContactNames.value.join(', ')}`
);
const copiedContactDetail = ref(false);
const copyContactDetail = async () => {
  if (!contactDetail.value || !navigator?.clipboard) return;
  try {
    await navigator.clipboard.writeText(contactDetail.value);
    copiedContactDetail.value = true;
    setTimeout(() => {
      copiedContactDetail.value = false;
    }, 1500);
  } catch {
    // Sem acesso à área de transferência; o dado continua visível.
  }
};

// Responsável no rodapé à direita: avatar só quando há foto (sem
// iniciais), nome no title; sem foto, o nome em texto como antes.
const owner = computed(() => props.deal.assignee || props.deal.creator || null);

// Responsáveis do card: principal primeiro, participantes depois, até
// 3 visíveis e o resto em +N. Sem participantes, é só o principal,
// como antes.
const responsibleUsers = computed(() => {
  const users = [owner.value, ...(props.deal.participants || [])].filter(
    Boolean
  );
  return users.filter(
    (user, index) => users.findIndex(other => other.id === user.id) === index
  );
});
const visibleResponsibleUsers = computed(() =>
  responsibleUsers.value.slice(0, 3)
);
const extraResponsibleCount = computed(
  () => responsibleUsers.value.length - visibleResponsibleUsers.value.length
);
const responsibleTitle = computed(
  () =>
    `${t('KANBAN.ASSIGNEE')}: ${responsibleUsers.value
      .map(user => user.name)
      .join(', ')}`
);

const formattedAmount = computed(() => {
  const amount = (props.deal.amount_in_cents || 0) / 100;
  return new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format(amount);
});

// O estado do prazo é calculado aqui, no horário local do navegador, a
// partir de scheduled_at: os flags overdue/due_today que vêm do backend
// são calculados no fuso do servidor (UTC), e a "hoje" da usuária
// (America/Sao_Paulo) diverge dele por algumas horas todo dia. O
// vencimento é por data e hora, não só por dia:
// - verde: dia futuro; amarelo: vence hoje e ainda não passou da hora;
// - vermelho: data e hora já passaram.
const taskDueInfo = computed(() => {
  const nextEvent = props.deal.next_event;
  if (!nextEvent?.scheduled_at || nextEvent.done) return null;
  return cardDueInfo(nextEvent.scheduled_at);
});
const taskDueState = computed(() => taskDueInfo.value?.state || 'none');
const taskDueClass = computed(() => cardDueClass(taskDueState.value));

const dueDateTime = computed(() => {
  const due = new Date(props.deal.next_event.scheduled_at);
  return due.toLocaleString('pt-BR', {
    day: '2-digit',
    month: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  });
});

// Selo minimalista, igual ao exemplo aprovado: reloginho + tempo
// curto ("1m", "1h", "Amanhã", "2d"); vencido em vermelho.
const taskDueText = computed(() => cardDueLabel(taskDueInfo.value, t));
const taskDueIcon = 'i-lucide-clock';

// Título do selo: nome da tarefa + data e hora completas do vencimento.
const taskDueTitle = computed(() => {
  const title = props.deal.next_event?.title;
  return title ? `${title} · ${dueDateTime.value}` : dueDateTime.value;
});

// A borda do card acompanha a cor do prazo: verde em dia, amarelo vence
// hoje, vermelho vencido. Sem tarefa com data, a borda fica neutra.
// Prazo vencido/hoje continua mandando na borda (alerta); fora
// isso, a borda é a cor da etapa. O selo do prazo segue visível.
const cardBorderClass = computed(() => {
  if (taskDueState.value === 'overdue')
    return 'border border-l-4 border-red-500 dark:border-red-500';
  if (taskDueState.value === 'due_today')
    return 'border border-l-4 border-amber-500 dark:border-amber-500';
  if (props.stageColor) return 'border border-l-4 border-slate-200 dark:border-white/10';
  if (taskDueState.value === 'future')
    return 'border border-l-4 border-green-500 dark:border-green-500';
  return 'border border-l-4 border-slate-200 dark:border-white/10';
});
const cardBorderStyle = computed(() =>
  props.stageColor &&
  taskDueState.value !== 'overdue' &&
  taskDueState.value !== 'due_today'
    ? { borderLeftColor: props.stageColor }
    : undefined
);
// Cara do site (print aprovado): card limpo, barrinha colorida da
// etapa na esquerda, sem faixa clara no topo. Só visual: nenhum
// campo/configuração do card muda.
const cardHeaderStyle = computed(() => undefined);

// Selo de negócio parado: dias desde a última troca de etapa (ou a
// criação, se nunca trocou); só para negócios abertos, a partir de 3 dias.
const stalledDays = computed(() => {
  if (props.deal.status !== 'open' || !props.deal.last_stage_change_at) return 0;
  const diffMs =
    Date.now() - new Date(props.deal.last_stage_change_at).getTime();
  return Math.floor(diffMs / 86_400_000);
});

const stalledClass = computed(() => {
  if (stalledDays.value >= 7)
    return 'bg-red-100 text-red-800 dark:bg-red-900/60 dark:text-red-200';
  return 'bg-amber-100 text-amber-800 dark:bg-amber-900/60 dark:text-amber-200';
});

// Data prevista de fechamento: a data vem do servidor como "AAAA-MM-DD";
// o "T00:00:00" faz o navegador ler como data local, não UTC.
const closeDate = computed(() => {
  if (!props.deal.expected_close_at) return null;
  return new Date(`${props.deal.expected_close_at}T00:00:00`);
});

const closeOverdue = computed(() => {
  if (props.deal.status !== 'open' || !closeDate.value) return false;
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  return closeDate.value < today;
});

const closeDateText = computed(() => {
  if (!closeDate.value) return '';
  return closeDate.value.toLocaleDateString('pt-BR', {
    day: '2-digit',
    month: '2-digit',
  });
});

const closeDateFull = computed(() => {
  if (!closeDate.value) return '';
  return closeDate.value.toLocaleDateString('pt-BR');
});

// Pontuação do lead: só aparece quando o negócio tem pontos; a cor é a
// da categoria (quente/morno/frio) do funil.
const scoreCategory = computed(() => props.deal.score_category || 'cold');

const scoreBadgeClass = computed(() => {
  if (scoreCategory.value === 'hot')
    return 'bg-red-100 text-red-800 dark:bg-red-900/60 dark:text-red-200';
  if (scoreCategory.value === 'warm')
    return 'bg-amber-100 text-amber-800 dark:bg-amber-900/60 dark:text-amber-200';
  return 'bg-sky-100 text-sky-800 dark:bg-sky-900/60 dark:text-sky-200';
});

const scoreLabel = computed(() => {
  if (scoreCategory.value === 'hot') return t('KANBAN.LEAD_SCORING_CATEGORY_HOT');
  if (scoreCategory.value === 'warm') return t('KANBAN.LEAD_SCORING_CATEGORY_WARM');
  return t('KANBAN.LEAD_SCORING_CATEGORY_COLD');
});

// Caixinha de selos igual à área da mensagem do card de Leads:
// só aparece quando há selo para mostrar, nunca vazia.
const hasBadges = computed(
  () =>
    (isVisible('amount') && props.deal.amount_in_cents > 0) ||
    (props.deal.score || 0) > 0 ||
    props.deal.contact_type === 'company' ||
    (props.deal.products && props.deal.products.length > 0) ||
    stalledDays.value >= 3
);

// Segunda linha do card: empresa (PJ) ou nome do contato.
const secondLine = computed(
  () => props.deal.company_name || props.deal.contact?.name || ''
);
// Menu da tarefa direto no card: clicar no selo abre
// concluir/adiar/editar/excluir sem abrir a gaveta; sem tarefa, nada
// aparece no card e a criação rápida é pela gavetinha. O painel expande
// dentro do card (não é popover) para não ser cortado pela rolagem da
// coluna nem estourar no celular.
const taskPanel = ref(null); // null | 'menu' | 'edit' | 'create'
const taskForm = ref({ title: '', scheduled_at: '' });
const taskBusy = ref(false);

const toDatetimeLocal = date => {
  const pad = number => String(number).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(
    date.getDate()
  )}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
};

const closeTaskPanel = () => {
  taskPanel.value = null;
};

const toggleTaskMenu = () => {
  taskPanel.value = taskPanel.value === 'menu' ? null : 'menu';
};

const openCreateTask = () => {
  const tomorrow = new Date();
  tomorrow.setDate(tomorrow.getDate() + 1);
  tomorrow.setHours(9, 0, 0, 0);
  taskForm.value = { title: '', scheduled_at: toDatetimeLocal(tomorrow) };
  taskPanel.value = 'create';
};

const openEditTask = () => {
  taskForm.value = {
    title: props.deal.next_event?.title || '',
    scheduled_at: props.deal.next_event?.scheduled_at
      ? toDatetimeLocal(new Date(props.deal.next_event.scheduled_at))
      : '',
  };
  taskPanel.value = 'edit';
};

// Roda a ação, fecha o painel e atualiza só este card (refreshDeal);
// se falhar, o erro aparece e o painel continua aberto.
const runTaskAction = async action => {
  if (taskBusy.value) return;
  taskBusy.value = true;
  try {
    await action();
    closeTaskPanel();
    store.dispatch('kanban/refreshDeal', props.deal.id);
  } catch {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    taskBusy.value = false;
  }
};

const completeTask = () =>
  runTaskAction(() =>
    store.dispatch('kanban/updateDealEvent', {
      dealId: props.deal.id,
      id: props.deal.next_event.id,
      done: true,
    })
  );

// Adiar muda o vencimento: +1 hora, amanhã no mesmo horário ou
// próxima semana. Tarefa já vencida adia a partir de agora, para o
// novo prazo nunca nascer vencido.
const postponeTask = ({ hours = 0, days = 0 }) => {
  const due = new Date(props.deal.next_event.scheduled_at);
  const now = new Date();
  const base = due > now ? due : now;
  const next = new Date(base);
  next.setHours(next.getHours() + hours);
  next.setDate(next.getDate() + days);
  if (days > 0) next.setHours(due.getHours(), due.getMinutes(), 0, 0);
  if (next <= now) next.setDate(next.getDate() + 1);
  return runTaskAction(() =>
    store.dispatch('kanban/updateDealEvent', {
      dealId: props.deal.id,
      id: props.deal.next_event.id,
      scheduled_at: next.toISOString(),
    })
  );
};

const saveTaskForm = () => {
  const title = taskForm.value.title.trim();
  if (!title) return;
  const scheduledAt = taskForm.value.scheduled_at
    ? new Date(taskForm.value.scheduled_at).toISOString()
    : null;
  if (taskPanel.value === 'edit') {
    runTaskAction(() =>
      store.dispatch('kanban/updateDealEvent', {
        dealId: props.deal.id,
        id: props.deal.next_event.id,
        title,
        scheduled_at: scheduledAt,
      })
    );
  } else {
    runTaskAction(() =>
      store.dispatch('kanban/createDealEvent', {
        dealId: props.deal.id,
        kind: 'activity',
        title,
        scheduled_at: scheduledAt,
        schedule_type: 'reminder',
      })
    );
  }
};

const deleteTask = () => {
  if (!window.confirm(t('KANBAN.DELETE_TASK_CONFIRM'))) return;
  runTaskAction(() =>
    store.dispatch('kanban/deleteDealEvent', {
      dealId: props.deal.id,
      id: props.deal.next_event.id,
    })
  );
};

// Gavetinha lateral (hover), igual à do Leads: ações do negócio sem
// abrir a gaveta. Ganhar/perder/excluir passam pelos mesmos caminhos
// do arrastar para as zonas (confirmação e motivo continuam lá).
const canDelete = computed(() =>
  canDeleteDeals(store.getters.getCurrentUser, store.getters.getCurrentAccountId)
);
const railActions = computed(() => {
  const actions = [
    {
      key: 'new-task',
      icon: 'i-lucide-calendar-plus',
      label: t('KANBAN.NEW_TASK'),
      colorClass: 'text-sky-600 dark:text-sky-300',
    },
    {
      key: 'priority',
      icon: 'i-lucide-flag',
      label: t('KANBAN.PRIORITY'),
      colorClass: 'text-rose-500 dark:text-rose-300',
    },
  ];
  if (props.deal.status === 'open') {
    actions.push(
      {
        key: 'won',
        icon: 'i-lucide-trophy',
        label: t('KANBAN.MARK_AS_WON'),
        colorClass: 'text-green-700 dark:text-green-300',
      },
      {
        key: 'lost',
        icon: 'i-lucide-circle-x',
        label: t('KANBAN.MARK_AS_LOST'),
        colorClass: 'text-red-600 dark:text-red-300',
      }
    );
  }
  if (props.deal.conversation?.display_id) {
    actions.push({
      key: 'conversation',
      icon: 'i-lucide-message-circle',
      label: t('KANBAN.OPEN_CONVERSATION'),
      colorClass: 'text-violet-500 dark:text-violet-300',
    });
  }
  if (contactDetail.value) {
    actions.push({
      key: 'copy-contact',
      icon: 'i-lucide-copy',
      label: t('KANBAN.COPY_VALUE'),
      colorClass: 'text-teal-600 dark:text-teal-300',
    });
  }
  if (canDelete.value) {
    actions.push({
      key: 'delete',
      icon: 'i-lucide-trash-2',
      label: t('KANBAN.DELETE_DEAL'),
      colorClass: 'text-red-600 dark:text-red-300',
    });
  }
  return actions;
});
const onRailAction = key => {
  if (key === 'new-task') openCreateTask();
  else if (key === 'priority') priorityMenuOpen.value = !priorityMenuOpen.value;
  else if (key === 'won') emit('mark-as-won', props.deal.id);
  else if (key === 'lost') emit('request-lost', props.deal.id);
  else if (key === 'delete') emit('request-delete', props.deal.id);
  else if (key === 'copy-contact') copyContactDetail();
  else if (key === 'conversation') {
    // Mesma rota do balãozinho do rodapé.
    router.push({
      name: 'inbox_conversation',
      params: { conversation_id: props.deal.conversation.display_id },
    });
  }
};

</script>

<template>
  <div
    class="atto-kanban-card group relative cursor-pointer focus-within:z-30 rounded-xl p-3 shadow-md transition hover:shadow-lg"
    :class="cardBorderClass"
    :style="cardBorderStyle"
  >
    <div
      class="flex items-start gap-2"
      :style="cardHeaderStyle"
    >
      <!-- Foto do contato igual ao card de Leads: sem foto, sem
        círculo e sem iniciais. -->
      <Avatar
        v-if="deal.contact?.thumbnail"
        :name="deal.contact.name"
        :src="deal.contact.thumbnail"
        :size="32"
        rounded-full
      />
      <div class="min-w-0 flex-1">
        <div class="flex items-start justify-between gap-2">
<span class="atto-kanban-card-name min-w-0 break-words text-sm leading-tight">
            {{ deal.name }}
          </span>
          <span
            v-if="stalledDays >= 3"
            class="i-lucide-triangle-alert shrink-0 text-base text-red-500"
            :title="t('KANBAN.STALLED_DAYS', { count: stalledDays })"
          />
          <!-- Notas do contato: mesma nota de Conversas/Leads. -->
          <CardNotes :contact-id="deal.contact?.id" button-class="size-7" />
          <button
            v-if="isVisible('priority') && deal.priority_level && deal.priority_level !== 'none'"
            type="button"
            class="flex size-7 shrink-0 items-center justify-center rounded-full ring-1 ring-slate-200 hover:bg-slate-100 dark:ring-slate-600 dark:hover:bg-slate-700"
            :title="`${t('KANBAN.PRIORITY')}: ${priorityLabel}`"
            :aria-label="`${t('KANBAN.PRIORITY')}: ${priorityLabel}`"
            @click.stop="priorityMenuOpen = !priorityMenuOpen"
            @mousedown.stop
            @pointerdown.stop
            @touchstart.stop
          >
            <span class="i-lucide-flag text-sm" :class="priorityClass" />
          </button>
        </div>
        <p
          v-if="secondLine"
          class="truncate text-xs leading-tight text-n-slate-11"
        >
          {{ secondLine }}
        </p>
        <!-- "de: WhatsApp" com a bolinha do canal, igual ao card de
          Leads; sem conversa/caixa, nada aparece. -->
        <div
          v-if="deal.conversation?.inbox_name"
          class="flex items-center gap-1 text-xs leading-tight text-n-slate-11"
        >
          <ChannelIcon
            v-if="channelInbox?.channel_type"
            :inbox="channelInbox"
            use-brand-icon
            class="size-4 shrink-0 text-n-slate-11"
          />
          <span class="truncate">
            {{
              t('KANBAN.CONVERSATION_KANBAN_FROM', {
                channel: deal.conversation.inbox_name,
              })
            }}
          </span>
        </div>
      </div>
      <span
        v-if="deal.status !== 'open'"
        class="shrink-0 rounded-full px-2 py-0.5 text-xs font-medium"
        :class="statusBadgeClass"
      >
        {{ statusLabel }}
      </span>
    </div>
    <div
      v-if="priorityMenuOpen"
      v-on-click-outside="() => (priorityMenuOpen = false)"
      class="mt-2 flex flex-col gap-1 rounded-lg border border-slate-200 bg-slate-50 p-2 dark:border-slate-700 dark:bg-slate-900"
      @click.stop
      @mousedown.stop
      @pointerdown.stop
      @touchstart.stop
    >
      <button
        v-for="option in priorityOptions"
        :key="option.value"
        type="button"
        class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-white disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
        :disabled="priorityBusy"
        @click.stop="setPriority(option.value)"
      >
        <span class="size-2 shrink-0 rounded-full" :class="option.dotClass" />
        <span class="flex-1">{{ t(option.labelKey) }}</span>
        <span
          v-if="(deal.priority_level || 'none') === option.value"
          class="i-lucide-check shrink-0 text-base text-woot-500"
        />
      </button>
    </div>
    <div
      v-if="hasBadges"
      class="mt-2 flex flex-wrap items-center gap-1.5"
    >
      <span
        v-if="isVisible('amount') && deal.amount_in_cents > 0"
        class="atto-kanban-amount font-extrabold"
      >
        {{ formattedAmount }}
      </span>
      <span
        v-if="(deal.score || 0) > 0"
        class="rounded-full px-2 py-0.5 text-xs font-medium"
        :class="scoreBadgeClass"
      >
        {{ scoreLabel }} · {{ deal.score }}
      </span>
      <span
        v-if="deal.contact_type === 'company'"
        class="rounded-full bg-slate-100 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-700 dark:text-slate-200"
        :title="deal.company_name || t('KANBAN.CONTACT_TYPE_COMPANY')"
      >
        PJ
      </span>
      <span
        v-if="deal.products && deal.products.length > 0"
        class="rounded-full bg-slate-100 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-700 dark:text-slate-200"
        :title="deal.products.map(item => item.product_name).join(', ')"
      >
        {{ t('KANBAN.PRODUCT_COUNT', { COUNT: deal.products.length }) }}
      </span>
      <span
        v-if="stalledDays >= 3"
        class="rounded-full px-2 py-0.5 text-xs font-medium"
        :class="stalledClass"
      >
        {{ t('KANBAN.STALLED_DAYS', { count: stalledDays }) }}
      </span>
    </div>
    <div v-if="deal.expected_close_at && deal.status === 'open'" class="mt-2">
      <span
        v-if="closeOverdue"
        class="rounded-full bg-red-100 px-2 py-0.5 text-xs font-medium text-red-800 dark:bg-red-900/60 dark:text-red-200"
      >
        {{ t('KANBAN.CLOSE_OVERDUE', { date: closeDateText }) }}
      </span>
      <span
        v-else
        class="rounded-full bg-slate-100 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-700 dark:text-slate-200"
      >
        {{ t('KANBAN.CLOSE_DATE', { date: closeDateFull }) }}
      </span>
    </div>
    <div
      v-if="isVisible('next_task') && (taskDueState !== 'none' || taskPanel)"
      v-on-click-outside="closeTaskPanel"
      class="mt-2"
      @click.stop
      @mousedown.stop
      @pointerdown.stop
      @touchstart.stop
    >
      <div class="flex justify-end">
        <button
          v-if="taskDueState !== 'none'"
          type="button"
          class="flex max-w-full items-center gap-1 rounded-md px-2 py-1 text-xs font-medium hover:opacity-80"
          :class="taskDueClass"
          :title="taskDueTitle"
          @click.stop="deal.status === 'open' && toggleTaskMenu()"
        >
          <span class="shrink-0 text-sm" :class="taskDueIcon" />
          <span class="shrink-0">{{ taskDueText }}</span>
        </button>
      </div>
      <div
        v-if="taskPanel === 'menu'"
        class="mt-2 flex flex-col gap-1 rounded-lg border border-slate-200 bg-slate-50 p-2 dark:border-slate-700 dark:bg-slate-900"
      >
        <p class="truncate px-1 text-xs font-semibold text-slate-700 dark:text-slate-200">
          {{ taskDueTitle }}
        </p>
        <button
          type="button"
          class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-white disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
          :disabled="taskBusy"
          @click.stop="completeTask"
        >
          <span class="i-lucide-circle-check shrink-0 text-base text-green-700 dark:text-green-300" />
          {{ t('KANBAN.COMPLETE_TASK') }}
        </button>
        <p class="px-2 pt-1 text-xs font-medium text-n-slate-11">
          {{ t('KANBAN.POSTPONE_TASK') }}
        </p>
        <div class="flex flex-wrap gap-1 px-1">
          <button
            type="button"
            class="min-h-9 rounded-md bg-white px-2 text-xs font-medium text-slate-700 ring-1 ring-slate-200 hover:text-woot-500 disabled:opacity-50 dark:bg-slate-800 dark:text-slate-200 dark:ring-slate-700"
            :disabled="taskBusy"
            @click.stop="postponeTask({ hours: 1 })"
          >
            {{ t('KANBAN.POSTPONE_HOUR') }}
          </button>
          <button
            type="button"
            class="min-h-9 rounded-md bg-white px-2 text-xs font-medium text-slate-700 ring-1 ring-slate-200 hover:text-woot-500 disabled:opacity-50 dark:bg-slate-800 dark:text-slate-200 dark:ring-slate-700"
            :disabled="taskBusy"
            @click.stop="postponeTask({ days: 1 })"
          >
            {{ t('KANBAN.POSTPONE_TOMORROW') }}
          </button>
          <button
            type="button"
            class="min-h-9 rounded-md bg-white px-2 text-xs font-medium text-slate-700 ring-1 ring-slate-200 hover:text-woot-500 disabled:opacity-50 dark:bg-slate-800 dark:text-slate-200 dark:ring-slate-700"
            :disabled="taskBusy"
            @click.stop="postponeTask({ days: 7 })"
          >
            {{ t('KANBAN.POSTPONE_WEEK') }}
          </button>
        </div>
        <button
          type="button"
          class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-slate-700 hover:bg-white disabled:opacity-50 dark:text-slate-200 dark:hover:bg-slate-800"
          :disabled="taskBusy"
          @click.stop="openEditTask"
        >
          <span class="i-lucide-pencil shrink-0 text-base" />
          {{ t('KANBAN.EDIT') }}
        </button>
        <button
          type="button"
          class="flex min-h-9 items-center gap-2 rounded-md px-2 text-left text-sm text-red-600 hover:bg-white disabled:opacity-50 dark:text-red-400 dark:hover:bg-slate-800"
          :disabled="taskBusy"
          @click.stop="deleteTask"
        >
          <span class="i-lucide-trash-2 shrink-0 text-base" />
          {{ t('KANBAN.DELETE_TASK') }}
        </button>
      </div>
      <form
        v-else-if="taskPanel === 'edit' || taskPanel === 'create'"
        class="mt-2 flex flex-col gap-2 rounded-lg border border-slate-200 bg-slate-50 p-2 dark:border-slate-700 dark:bg-slate-900"
        @submit.prevent="saveTaskForm"
      >
        <input
          v-model="taskForm.title"
          type="text"
          class="min-h-9 w-full rounded-md border border-slate-300 bg-white px-2 text-sm text-slate-900 outline-none focus:border-woot-500 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          :placeholder="t('KANBAN.TASK_TITLE_PLACEHOLDER')"
          :aria-label="t('KANBAN.TASK_TITLE')"
        />
        <input
          v-model="taskForm.scheduled_at"
          type="datetime-local"
          class="min-h-9 w-full rounded-md border border-slate-300 bg-white px-2 text-sm text-slate-900 outline-none focus:border-woot-500 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          :aria-label="t('KANBAN.TASK_DUE_AT')"
        />
        <div class="flex justify-end gap-1">
          <button
            type="button"
            class="min-h-9 rounded-md px-3 text-sm font-medium text-slate-600 hover:bg-white disabled:opacity-50 dark:text-slate-300 dark:hover:bg-slate-800"
            :disabled="taskBusy"
            @click.stop="closeTaskPanel"
          >
            {{ t('KANBAN.CANCEL') }}
          </button>
          <button
            type="submit"
            class="min-h-9 rounded-md bg-woot-500 px-3 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
            :disabled="taskBusy || !taskForm.title.trim()"
          >
            {{ t('KANBAN.SAVE') }}
          </button>
        </div>
      </form>
    </div>
    <CardAttributesMore :items="attributeItems" />
    <div class="mt-1.5 flex items-center justify-between gap-2">
      <div v-if="isVisible('contact') && deal.contact" class="min-w-0 flex-1">
        <ContactHovercard
          :contact-id="deal.contact.id"
          :contact-name="deal.contact.name"
          :conversation-display-id="deal.conversation?.display_id"
          class="max-w-full"
        >
        <router-link
          :to="{
            name: 'contacts_edit',
            params: {
              accountId: route.params.accountId,
              contactId: deal.contact.id,
            },
          }"
          class="flex min-h-9 max-w-full items-center gap-1.5 text-xs font-medium text-slate-700 hover:text-woot-500 hover:underline dark:text-slate-200"
          @click.stop
          @mousedown.stop
          @pointerdown.stop
          @touchstart.stop
        >
          <span class="i-lucide-user shrink-0 text-sm text-n-slate-11" />
          <span class="break-words">{{ deal.contact.name }}</span>
        </router-link>
        </ContactHovercard>
        <button
          v-if="contactDetail"
          type="button"
          class="-mt-1 flex max-w-full items-center gap-1 truncate pl-5 text-left text-xs text-slate-600 hover:text-woot-500 dark:text-slate-400"
          :title="
            copiedContactDetail ? t('KANBAN.COPIED') : t('KANBAN.COPY_VALUE')
          "
          @click.stop="copyContactDetail"
          @mousedown.stop
          @pointerdown.stop
          @touchstart.stop
        >
          <span class="truncate">{{ contactDetail }}</span>
          <span
            class="shrink-0"
            :class="copiedContactDetail ? 'i-lucide-check' : 'i-lucide-copy'"
          />
        </button>
        <p
          v-if="additionalContactNames.length"
          class="flex max-w-full items-center gap-1 truncate pl-5 text-xs text-n-slate-11"
          :title="additionalContactsTitle"
        >
          <span class="i-lucide-users shrink-0 text-sm text-n-slate-11" />
          <span class="truncate">{{ additionalContactsLabel }}</span>
        </p>
      </div>
      <router-link
        v-if="deal.conversation?.display_id"
        :to="{
          name: 'inbox_conversation',
          params: { conversation_id: deal.conversation.display_id },
        }"
        class="flex size-9 shrink-0 items-center justify-center rounded-lg text-violet-500 transition hover:bg-violet-100 dark:text-violet-300 dark:hover:bg-violet-500/20"
        :title="deal.conversation?.inbox_name || t('KANBAN.CONVERSATION')"
        @click.stop
        @mousedown.stop
        @pointerdown.stop
        @touchstart.stop
      >
        <ChannelIcon
          v-if="channelInbox?.channel_type"
          :inbox="channelInbox"
          use-brand-icon
          class="size-4 shrink-0"
        />
        <span v-else class="i-lucide-message-circle text-base" />
      </router-link>
      <span
        v-if="isVisible('assignee') && responsibleUsers.length"
        class="flex shrink-0 items-center gap-1"
        :title="responsibleTitle"
      >
        <span
          v-for="user in visibleResponsibleUsers"
          :key="user.id"
          class="flex items-center"
        >
          <Avatar
            v-if="user.avatar_url"
            :name="user.name"
            :src="user.avatar_url"
            :size="24"
            rounded-full
          />
          <span
            v-else
            class="max-w-20 truncate rounded-full bg-slate-100 px-1.5 py-0.5 text-xs text-slate-600 dark:bg-slate-800 dark:text-slate-200"
          >
            {{ user.name }}
          </span>
        </span>
        <span
          v-if="extraResponsibleCount > 0"
          class="rounded-full bg-slate-100 px-1.5 py-0.5 text-xs font-medium text-slate-600 dark:bg-slate-800 dark:text-slate-200"
        >
          +{{ extraResponsibleCount }}
        </span>
      </span>
    </div>
      <CardActionRail :actions="railActions" @action="onRailAction" />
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
.atto-kanban-amount {
  color: #d97706;
  font-size: 15px;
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
:global(.dark) .atto-kanban-amount {
  color: #fbbf24;
}
:global(.dark) .atto-kanban-card .text-n-slate-11 {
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
