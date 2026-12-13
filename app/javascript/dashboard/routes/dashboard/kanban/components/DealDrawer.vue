<script setup>
import { ref, computed, onMounted, watch, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { getInboxIconByType } from 'dashboard/helper/inbox';
import { canDeleteDeals } from 'dashboard/helper/agentPermissions';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import DealCustomFieldInputs from './DealCustomFieldInputs.vue';

const props = defineProps({
  dealId: {
    type: [Number, String],
    required: true,
  },
  stages: {
    type: Array,
    default: () => [],
  },
  pipelineId: {
    type: [Number, String],
    default: null,
  },
  customFieldDefinitions: {
    type: Array,
    default: () => [],
  },
  // Seção para abrir rolada e destacada (ex.: 'tasks' ao clicar no
  // relógio da tarefa no card). Sem valor, abre no topo.
  initialSection: {
    type: String,
    default: null,
  },
});

const emit = defineEmits(['close', 'saved']);

const { t } = useI18n();
const store = useStore();

const deal = computed(() => store.getters['kanban/getDealById'](props.dealId));
const agents = useMapGetter('agents/getAgents');
// Excluir negócio: só administradora ou liberação por atendente.
const showDeleteDeal = computed(() =>
  canDeleteDeals(
    store.getters.getCurrentUser,
    store.getters.getCurrentAccountId
  )
);

// O atalho da conversa mostra o ícone do canal (WhatsApp, e-mail,
// Instagram, TikTok...), igual à lista de conversas.
const conversationIcon = computed(() => {
  const conversation = deal.value?.conversation;
  if (!conversation?.channel_type) return 'i-lucide-message-circle';
  return getInboxIconByType(conversation.channel_type, conversation.medium);
});
const pipelineName = computed(
  () =>
    store.getters['kanban/getPipelineById'](props.pipelineId)?.name || ''
);

// Nomes dos atributos do contato, como aparecem nas configurações de
// atributos (sem definição, mostra a chave do atributo).
const contactAttributeDefinitions = computed(
  () => store.getters['attributes/getContactAttributes']
);

// Atributos preenchidos do contato do negócio, com o nome de exibição.
const filledContactAttributes = computed(() => {
  const customAttributes = deal.value?.contact?.custom_attributes || {};
  return Object.entries(customAttributes)
    .filter(
      ([, value]) => value !== '' && value !== null && value !== undefined
    )
    .map(([key, value]) => {
      const definition = contactAttributeDefinitions.value.find(
        item => item.attributeKey === key
      );
      return {
        key,
        label: definition?.attributeDisplayName || key,
        value: Array.isArray(value) ? value.join(', ') : value,
      };
    });
});

// Sem telefone e sem atributo preenchido, a seção nem aparece.
const hasContactDetails = computed(
  () =>
    !!deal.value?.contact?.phone_number ||
    filledContactAttributes.value.length > 0
);

// Clicar no ícone copia o valor (telefone ou atributo) para a área de
// transferência; o ícone vira um ✓ por 1,5s para confirmar.
const copiedContactKey = ref(null);

const copyContactValue = async (key, value) => {
  if (!value || !navigator?.clipboard) return;
  try {
    await navigator.clipboard.writeText(String(value));
    copiedContactKey.value = key;
    setTimeout(() => {
      if (copiedContactKey.value === key) copiedContactKey.value = null;
    }, 1500);
  } catch {
    // Sem acesso à área de transferência; o valor continua visível.
  }
};
const stageOptionLabel = stage =>
  pipelineName.value ? `${pipelineName.value} – ${stage.name}` : stage.name;
const events = computed(() =>
  store.getters['kanban/getDealEvents'](props.dealId)
);
const notes = computed(() =>
  store.getters['kanban/getDealNotes'](props.dealId)
);

const form = ref({
  name: '',
  stage_id: null,
  priority_level: 'none',
  status: 'open',
  amount: '',
  expected_close_at: '',
  source: 'other',
  contact_type: 'individual',
  company_name: '',
  assignee_id: null,
  custom_attributes: {},
  value_mode: 'manual',
});

// Motivos de perda: lista fixa; "Outro" abre um campo de texto livre e o
// motivo salvo é o texto digitado, não a palavra "Outro".
const LOST_REASON_OPTIONS = [
  'Não aprovado',
  'Desistiu',
  'Fechou com outro banco',
  'Sem margem',
  'Documento incompleto',
  'Outro',
];

const lostReasonOption = ref('');
const lostReasonOther = ref('');

const initLostReason = currentDeal => {
  const reason = currentDeal?.lost_reason || '';
  if (LOST_REASON_OPTIONS.includes(reason)) {
    lostReasonOption.value = reason;
    lostReasonOther.value = '';
  } else if (reason) {
    lostReasonOption.value = 'Outro';
    lostReasonOther.value = reason;
  } else {
    lostReasonOption.value = '';
    lostReasonOther.value = '';
  }
};
const isSaving = ref(false);

const newNoteBody = ref('');
const editingNoteId = ref(null);
const editingNoteBody = ref('');
const noteToDelete = ref(null);
const confirmDialogRef = ref(null);

const newTask = ref({
  title: '',
  scheduled_at: '',
  schedule_type: 'reminder',
  message_content: '',
});
const editingTaskId = ref(null);
const tasksSectionRef = ref(null);
const highlightTasks = ref(false);
const taskTitleRef = ref(null);
const showNextTaskHint = ref(false);

const resetTaskForm = () => {
  newTask.value = {
    title: '',
    scheduled_at: '',
    schedule_type: 'reminder',
    message_content: '',
  };
  editingTaskId.value = null;
  showNextTaskHint.value = false;
};

// O input datetime-local espera "AAAA-MM-DDTHH:mm" no horário local;
// a API devolve ISO em UTC.
const toDatetimeLocal = value => {
  if (!value) return '';
  const date = new Date(value);
  const pad = number => String(number).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(
    date.getDate()
  )}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
};

const scrollToTasks = () => {
  if (props.initialSection !== 'tasks') return;
  highlightTasks.value = true;
  nextTick(() =>
    tasksSectionRef.value?.scrollIntoView({
      behavior: 'smooth',
      block: 'start',
    })
  );
};

// Movimentações de etapa/status e notificações enviadas (a frente 3 cria
// os eventos de notificação; aqui só listamos os que já existem).
const HISTORY_KINDS = [
  'deal_stage_change',
  'deal_opened',
  'deal_won',
  'deal_lost',
  'deal_reopened',
];
const historyEvents = computed(() =>
  events.value
    .filter(
      event =>
        HISTORY_KINDS.includes(event.kind) ||
        event.kind?.startsWith('notification')
    )
    .slice()
    .sort((a, b) => new Date(b.created_at) - new Date(a.created_at))
);

const tasks = computed(() =>
  events.value.filter(event => event.kind === 'activity')
);
const pendingTasks = computed(() =>
  tasks.value
    .filter(event => !event.done)
    .slice()
    .sort((a, b) => {
      if (!a.scheduled_at) return 1;
      if (!b.scheduled_at) return -1;
      return new Date(a.scheduled_at) - new Date(b.scheduled_at);
    })
);
const doneTasks = computed(() =>
  tasks.value
    .filter(event => event.done)
    .slice()
    .sort((a, b) => new Date(b.done_at) - new Date(a.done_at))
);

const priorityOptions = [
  { value: 'none', label: t('KANBAN.PRIORITY_NONE') },
  { value: 'low', label: t('KANBAN.PRIORITY_LOW') },
  { value: 'medium', label: t('KANBAN.PRIORITY_MEDIUM') },
  { value: 'high', label: t('KANBAN.PRIORITY_HIGH') },
];

const statusOptions = [
  { value: 'open', label: t('KANBAN.STATUS_OPEN') },
  { value: 'won', label: t('KANBAN.STATUS_WON') },
  { value: 'lost', label: t('KANBAN.STATUS_LOST') },
];

const statusBadgeClass = computed(() => {
  if (deal.value.status === 'won') return 'bg-green-100 text-green-800 dark:bg-green-900/60 dark:text-green-200';
  if (deal.value.status === 'lost') return 'bg-red-100 text-red-800 dark:bg-red-900/60 dark:text-red-200';
  return 'bg-slate-100 text-slate-700 dark:bg-slate-700 dark:text-slate-200';
});

const statusLabel = computed(() => {
  if (deal.value.status === 'won') return t('KANBAN.STATUS_WON');
  if (deal.value.status === 'lost') return t('KANBAN.STATUS_LOST');
  return t('KANBAN.STATUS_OPEN');
});

const formatDateTime = value => new Date(value).toLocaleString('pt-BR');

const initForm = currentDeal => {
  form.value = {
    name: currentDeal?.name || '',
    stage_id: currentDeal?.stage_id || props.stages[0]?.id || null,
    priority_level: currentDeal?.priority_level || 'none',
    status: currentDeal?.status || 'open',
    amount: currentDeal ? (currentDeal.amount_in_cents || 0) / 100 : '',
    expected_close_at: currentDeal?.expected_close_at || '',
    source: currentDeal?.source || 'other',
    contact_type: currentDeal?.contact_type || 'individual',
    company_name: currentDeal?.company_name || '',
    assignee_id: currentDeal?.assignee_id || null,
    custom_attributes: { ...(currentDeal?.custom_attributes || {}) },
    value_mode: currentDeal?.value_mode || 'manual',
  };
  initLostReason(currentDeal);
};

const loadDealData = () => {
  store.dispatch('kanban/getDealEvents', props.dealId);
  store.dispatch('kanban/getDealNotes', props.dealId);
  if (store.getters['attributes/getContactAttributes'].length === 0) {
    store.dispatch('attributes/get');
  }
  if (store.getters['kanban/getProducts'].length === 0) {
    store.dispatch('kanban/getProducts').catch(() => {});
  }
  if (!agents.value?.length) {
    store.dispatch('agents/get');
  }
};

onMounted(() => {
  initForm(deal.value);
  loadDealData();
  scrollToTasks();
});

watch(
  () => props.dealId,
  () => {
    initForm(deal.value);
    loadDealData();
    scrollToTasks();
  }
);

// Se o negócio sumir do quadro (excluído em outro lugar), fecha a gaveta.
watch(
  () => deal.value?.id,
  id => {
    if (!id) emit('close');
  }
);

const onCustomFieldChange = ({ id, value }) => {
  form.value.custom_attributes[id] = value;
};

const buildPayload = () => {
  const payload = {
    name: form.value.name.trim(),
    stage_id: form.value.stage_id,
    priority_level: form.value.priority_level,
    amount_in_cents: Math.round(Number(form.value.amount || 0) * 100),
    expected_close_at: form.value.expected_close_at || null,
    source: form.value.source,
    contact_type: form.value.contact_type,
    company_name:
      form.value.contact_type === 'company'
        ? form.value.company_name.trim()
        : '',
    status: form.value.status,
    lost_reason:
      lostReasonOption.value === 'Outro'
        ? lostReasonOther.value.trim()
        : lostReasonOption.value,
    assignee_id: form.value.assignee_id || null,
    value_mode: form.value.value_mode,
  };
  // Só envia os valores dos campos que ainda existem no funil; campo
  // limpo some do negócio (a chave não vai no payload).
  const customAttributes = {};
  props.customFieldDefinitions.forEach(definition => {
    const value = form.value.custom_attributes[definition.id];
    if (value !== '' && value !== null && value !== undefined) {
      customAttributes[definition.id] = value;
    }
  });
  payload.custom_attributes = customAttributes;
  return payload;
};

const save = async () => {
  if (!form.value.name.trim()) {
    useAlert(t('KANBAN.API.ERROR'));
    return;
  }
  isSaving.value = true;
  try {
    await store.dispatch('kanban/updateDeal', {
      id: props.dealId,
      ...buildPayload(),
    });
    useAlert(t('KANBAN.API.UPDATE_SUCCESS'));
    initForm(deal.value);
    emit('saved');
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

// Ações rápidas no topo da gaveta: salvar (disco), ganho (flag),
// perdido (X) e excluir (lixeira). O ganho grava na hora para não
// perder a mudança de etapa; o perdido só prepara o status e rola até
// o motivo da perda, que é escolhido antes de salvar.
const confirmDeleteDealRef = ref(null);
const lostReasonSectionRef = ref(null);

const onMarkAsWon = async () => {
  form.value.status = 'won';
  lostReasonOption.value = '';
  lostReasonOther.value = '';
  await save();
};

const onMarkAsLost = () => {
  form.value.status = 'lost';
  nextTick(() =>
    lostReasonSectionRef.value?.scrollIntoView({
      behavior: 'smooth',
      block: 'center',
    })
  );
};

const onRequestDeleteDeal = () => {
  confirmDeleteDealRef.value?.open?.();
};

const onConfirmDeleteDeal = async () => {
  try {
    await store.dispatch('kanban/deleteDeal', props.dealId);
    emit('close');
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

// Prioridade em ícones: a cor segue o card (alta vermelha, média
// âmbar, baixa verde, sem prioridade cinza); o nível ativo fica
// destacado e o clique só prepara a mudança — o disco grava.
const priorityFlagClass = level => {
  if (form.value.priority_level !== level)
    return 'text-slate-400 hover:bg-slate-100 dark:hover:bg-slate-800';
  if (level === 'high')
    return 'bg-red-100 text-red-600 dark:bg-red-900/60 dark:text-red-200';
  if (level === 'medium')
    return 'bg-amber-100 text-amber-600 dark:bg-amber-900/60 dark:text-amber-200';
  if (level === 'low')
    return 'bg-green-100 text-green-600 dark:bg-green-900/60 dark:text-green-200';
  return 'bg-slate-100 text-slate-500 dark:bg-slate-800 dark:text-slate-300';
};

// Produtos vinculados: catálogo da conta (opcional), com soma opcional do
// valor. O preço do vínculo é o preço do produto na hora do vínculo.
const products = computed(() =>
  store.getters['kanban/getProducts'].filter(product => product.active)
);
const linkedProducts = computed(() => deal.value?.products || []);
const unlinkedProducts = computed(() => {
  const linkedIds = new Set(linkedProducts.value.map(item => item.product_id));
  return products.value.filter(product => !linkedIds.has(product.id));
});
const selectedProductToAdd = ref(null);
const isLinkingProduct = ref(false);

const valueModeOptions = [
  { value: 'manual', label: t('KANBAN.PRODUCT_VALUE_MODE_MANUAL') },
  {
    value: 'products_sum',
    label: t('KANBAN.PRODUCT_VALUE_MODE_PRODUCTS_SUM'),
  },
];

const formatPrice = cents => {
  return new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format((cents || 0) / 100);
};

const addProduct = async () => {
  if (!selectedProductToAdd.value) return;
  isLinkingProduct.value = true;
  try {
    await store.dispatch('kanban/addDealProduct', {
      dealId: props.dealId,
      product_id: Number(selectedProductToAdd.value),
      quantity: 1,
    });
    selectedProductToAdd.value = null;
  } catch (error) {
    useAlert(error.message || t('KANBAN.API.ERROR'));
  } finally {
    isLinkingProduct.value = false;
  }
};

const removeProduct = async dealProduct => {
  try {
    await store.dispatch('kanban/removeDealProduct', {
      dealId: props.dealId,
      id: dealProduct.id,
    });
  } catch (error) {
    useAlert(error.message || t('KANBAN.API.ERROR'));
  }
};

const addNote = async () => {
  if (!newNoteBody.value.trim()) return;
  try {
    await store.dispatch('kanban/createDealNote', {
      dealId: props.dealId,
      body: newNoteBody.value.trim(),
    });
    newNoteBody.value = '';
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const startEditNote = note => {
  editingNoteId.value = note.id;
  editingNoteBody.value = note.body;
};

const saveEditNote = async note => {
  if (!editingNoteBody.value.trim()) return;
  try {
    await store.dispatch('kanban/updateDealNote', {
      dealId: props.dealId,
      id: note.id,
      body: editingNoteBody.value.trim(),
    });
    editingNoteId.value = null;
    editingNoteBody.value = '';
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const onRequestDeleteNote = note => {
  noteToDelete.value = note;
  confirmDialogRef.value?.open?.();
};

const onConfirmDeleteNote = async () => {
  const note = noteToDelete.value;
  noteToDelete.value = null;
  if (!note) return;
  try {
    await store.dispatch('kanban/deleteDealNote', {
      dealId: props.dealId,
      id: note.id,
    });
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const saveTask = async () => {
  if (!newTask.value.title.trim()) return;
  // Envio de mensagem precisa da mensagem escrita e de data/hora: sem
  // horário o job não saberia quando enviar.
  if (newTask.value.schedule_type === 'message') {
    if (!newTask.value.message_content.trim()) {
      useAlert(t('KANBAN.TASK_MESSAGE_REQUIRED'));
      return;
    }
    if (!newTask.value.scheduled_at) {
      useAlert(t('KANBAN.TASK_SCHEDULED_AT_REQUIRED'));
      return;
    }
  }
  const payload = {
    kind: 'activity',
    title: newTask.value.title.trim(),
    scheduled_at: newTask.value.scheduled_at || null,
    schedule_type: newTask.value.schedule_type,
    message_content:
      newTask.value.schedule_type === 'message'
        ? newTask.value.message_content.trim()
        : null,
  };
  try {
    if (editingTaskId.value) {
      await store.dispatch('kanban/updateDealEvent', {
        dealId: props.dealId,
        id: editingTaskId.value,
        ...payload,
      });
    } else {
      await store.dispatch('kanban/createDealEvent', {
        dealId: props.dealId,
        ...payload,
      });
    }
    resetTaskForm();
    store.dispatch('kanban/refreshDeal', props.dealId);
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const startEditTask = event => {
  editingTaskId.value = event.id;
  newTask.value = {
    title: event.title,
    scheduled_at: toDatetimeLocal(event.scheduled_at),
    schedule_type: event.schedule_type || 'reminder',
    message_content: event.message_content || '',
  };
};

const cancelEditTask = () => {
  resetTaskForm();
};

const toggleTaskDone = async event => {
  const wasDone = event.done;
  try {
    await store.dispatch('kanban/updateDealEvent', {
      dealId: props.dealId,
      id: event.id,
      done: !event.done,
    });
    store.dispatch('kanban/refreshDeal', props.dealId);
    // Tarefa concluída: sugere a próxima na hora — rola o formulário
    // para a vista, foca o título e mostra a dica.
    if (!wasDone) {
      showNextTaskHint.value = true;
      nextTick(() => {
        tasksSectionRef.value?.scrollIntoView({
          behavior: 'smooth',
          block: 'start',
        });
        taskTitleRef.value?.$el?.querySelector('input')?.focus();
      });
    }
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const deleteTask = async event => {
  try {
    await store.dispatch('kanban/deleteDealEvent', {
      dealId: props.dealId,
      id: event.id,
    });
    store.dispatch('kanban/refreshDeal', props.dealId);
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};
</script>

<template>
  <div
    class="fixed inset-0 z-40 bg-black/30"
    @click="$emit('close')"
  />
  <div
    class="fixed inset-y-0 right-0 z-50 flex w-full flex-col bg-white shadow-xl sm:max-w-lg dark:bg-slate-900"
    role="dialog"
    :aria-label="deal.name"
  >
    <div
      class="flex items-start justify-between gap-3 border-b border-slate-200 px-4 py-3 dark:border-slate-700"
    >
      <div class="min-w-0">
        <h2 class="truncate text-lg font-semibold text-slate-900 dark:text-slate-100">
          {{ deal.name }}
        </h2>
        <p class="truncate text-sm text-slate-500 dark:text-slate-400">
          {{ deal.contact?.name || '' }}
          <span
            class="ml-1 rounded-full px-2 py-0.5 text-xs font-medium"
            :class="statusBadgeClass"
          >
            {{ statusLabel }}
          </span>
        </p>
      </div>
      <div class="flex shrink-0 items-center gap-1.5">
        <button
          type="button"
          :disabled="isSaving"
          class="flex h-8 w-8 items-center justify-center rounded-md bg-green-600 text-white hover:bg-green-700 disabled:opacity-50"
          :title="t('KANBAN.SAVE')"
          :aria-label="t('KANBAN.SAVE')"
          @click="save"
        >
          <span class="i-lucide-save text-base" />
        </button>
        <button
          v-if="deal.status === 'open'"
          type="button"
          class="flex h-8 w-8 items-center justify-center rounded-md bg-green-100 text-green-700 hover:bg-green-200 dark:bg-green-900/60 dark:text-green-200"
          :title="t('KANBAN.MARK_AS_WON')"
          :aria-label="t('KANBAN.MARK_AS_WON')"
          @click="onMarkAsWon"
        >
          <span class="i-lucide-flag text-base" />
        </button>
        <button
          v-if="deal.status === 'open'"
          type="button"
          class="flex h-8 w-8 items-center justify-center rounded-md bg-red-100 text-red-700 hover:bg-red-200 dark:bg-red-900/60 dark:text-red-200"
          :title="t('KANBAN.MARK_AS_LOST')"
          :aria-label="t('KANBAN.MARK_AS_LOST')"
          @click="onMarkAsLost"
        >
          <span class="i-lucide-x text-base" />
        </button>
        <button
          v-if="showDeleteDeal"
          type="button"
          class="flex h-8 w-8 items-center justify-center rounded-md border border-slate-300 text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:text-slate-200 dark:hover:bg-slate-800"
          :title="t('KANBAN.DELETE')"
          :aria-label="t('KANBAN.DELETE')"
          @click="onRequestDeleteDeal"
        >
          <span class="i-lucide-trash-2 text-base" />
        </button>
        <button
          type="button"
          class="flex h-8 w-8 items-center justify-center rounded-md text-slate-500 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-slate-800"
          :aria-label="t('KANBAN.CLOSE')"
          @click="$emit('close')"
        >
          <span class="i-lucide-x text-base" />
        </button>
      </div>
    </div>

    <div class="flex-1 overflow-y-auto px-4 py-4">
      <div class="flex flex-col gap-4">
        <Input
          v-model="form.name"
          :label="t('KANBAN.DEAL_NAME')"
        />
        <div
          v-if="hasContactDetails"
          class="flex flex-col gap-2 border-t border-slate-200 pt-4 dark:border-slate-700"
        >
          <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
            {{ t('KANBAN.CONTACT') }}
          </h3>
          <dl class="flex flex-col gap-1.5">
            <div
              v-if="deal.contact?.phone_number"
              class="flex items-baseline gap-2 text-sm"
            >
              <dt
                class="w-24 shrink-0 text-xs text-slate-500 dark:text-slate-400"
              >
                {{ t('KANBAN.CONTACT_PHONE') }}
              </dt>
              <dd
                class="min-w-0 break-words text-slate-800 dark:text-slate-100"
              >
                {{ deal.contact.phone_number }}
              </dd>
              <button
                type="button"
                class="shrink-0 text-slate-400 hover:text-slate-600 dark:text-slate-500 dark:hover:text-slate-300"
                :title="
                  copiedContactKey === 'phone'
                    ? t('KANBAN.COPIED')
                    : t('KANBAN.COPY_VALUE')
                "
                @click="
                  copyContactValue('phone', deal.contact.phone_number)
                "
              >
                <span
                  :class="
                    copiedContactKey === 'phone'
                      ? 'i-lucide-check'
                      : 'i-lucide-copy'
                  "
                />
              </button>
            </div>
            <div
              v-for="attribute in filledContactAttributes"
              :key="attribute.key"
              class="flex items-baseline gap-2 text-sm"
            >
              <dt
                class="w-24 shrink-0 truncate text-xs text-slate-500 dark:text-slate-400"
                :title="attribute.label"
              >
                {{ attribute.label }}
              </dt>
              <dd
                class="min-w-0 break-words text-slate-800 dark:text-slate-100"
              >
                {{ attribute.value }}
              </dd>
              <button
                type="button"
                class="shrink-0 text-slate-400 hover:text-slate-600 dark:text-slate-500 dark:hover:text-slate-300"
                :title="
                  copiedContactKey === attribute.key
                    ? t('KANBAN.COPIED')
                    : t('KANBAN.COPY_VALUE')
                "
                @click="copyContactValue(attribute.key, attribute.value)"
              >
                <span
                  :class="
                    copiedContactKey === attribute.key
                      ? 'i-lucide-check'
                      : 'i-lucide-copy'
                  "
                />
              </button>
            </div>
          </dl>
        </div>
        <div class="grid grid-cols-1 gap-4 min-[380px]:grid-cols-2">
          <label
            class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
          >
            {{ t('KANBAN.STAGE') }}
            <select
              v-model="form.stage_id"
              class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            >
              <option
                v-for="stage in stages"
                :key="stage.id"
                :value="stage.id"
              >
                {{ stageOptionLabel(stage) }}
              </option>
            </select>
          </label>
          <div class="flex flex-col gap-1">
            <span class="text-sm font-medium text-slate-700 dark:text-slate-200">
              {{ t('KANBAN.PRIORITY') }}
            </span>
            <div class="flex gap-1">
              <button
                v-for="option in priorityOptions"
                :key="option.value"
                type="button"
                class="flex h-9 w-9 items-center justify-center rounded-lg"
                :class="priorityFlagClass(option.value)"
                :title="option.label"
                :aria-label="option.label"
                :aria-pressed="form.priority_level === option.value"
                @click="form.priority_level = option.value"
              >
                <span class="i-lucide-flag text-base" />
              </button>
            </div>
          </div>
        </div>
        <div class="grid grid-cols-1 gap-4 min-[380px]:grid-cols-2">
          <Input
            v-model="form.amount"
            type="number"
            :label="t('KANBAN.AMOUNT')"
            min="0"
            :disabled="form.value_mode === 'products_sum'"
          />
          <label
            class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
          >
            {{ t('KANBAN.ASSIGNEE') }}
            <select
              v-model="form.assignee_id"
              class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            >
              <option :value="null">{{ t('KANBAN.ASSIGNEE_NONE') }}</option>
              <option
                v-for="agent in agents"
                :key="agent.id"
                :value="agent.id"
              >
                {{ agent.name }}
              </option>
            </select>
          </label>
        </div>
        <label
          class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
        >
          {{ t('KANBAN.EXPECTED_CLOSE_AT') }}
          <input
            v-model="form.expected_close_at"
            type="date"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          />
        </label>
        <div class="border-t border-slate-200 pt-4 dark:border-slate-700">
          <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
            {{ t('KANBAN.PRODUCTS') }}
          </h3>
          <div class="mt-2 flex flex-col gap-2">
            <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
              {{ t('KANBAN.PRODUCT_VALUE_MODE') }}
              <select
                v-model="form.value_mode"
                class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option
                  v-for="option in valueModeOptions"
                  :key="option.value"
                  :value="option.value"
                >
                  {{ option.label }}
                </option>
              </select>
            </label>
            <p class="text-xs text-slate-500 dark:text-slate-400">
              {{ t('KANBAN.PRODUCT_VALUE_MODE_HELP') }}
            </p>
            <ul v-if="linkedProducts.length > 0" class="flex flex-col gap-2">
              <li
                v-for="item in linkedProducts"
                :key="item.id"
                class="flex items-center justify-between gap-2 rounded-lg bg-slate-50 px-3 py-2 text-sm dark:bg-slate-800"
              >
                <span class="text-slate-800 dark:text-slate-100">
                  {{ item.product_name }}
                  <span class="text-xs text-slate-500 dark:text-slate-400">
                    {{ formatPrice(item.line_total_cents) }}
                  </span>
                </span>
                <button
                  type="button"
                  class="text-xs font-medium text-red-600 hover:underline"
                  @click="removeProduct(item)"
                >
                  {{ t('KANBAN.PRODUCT_REMOVE') }}
                </button>
              </li>
            </ul>
            <p
              v-if="linkedProducts.length > 0"
              class="text-sm text-slate-600 dark:text-slate-300"
            >
              {{ t('KANBAN.PRODUCT_TOTAL') }}:
              {{ formatPrice(deal.products_total_cents) }}
            </p>
            <div v-if="unlinkedProducts.length > 0" class="flex gap-2">
              <select
                v-model="selectedProductToAdd"
                class="min-w-0 flex-1 rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option :value="null">{{ t('KANBAN.PRODUCT_SELECT') }}</option>
                <option
                  v-for="product in unlinkedProducts"
                  :key="product.id"
                  :value="product.id"
                >
                  {{ product.name }} — {{ formatPrice(product.amount) }}
                </option>
              </select>
              <button
                type="button"
                :disabled="!selectedProductToAdd || isLinkingProduct"
                class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
                @click="addProduct"
              >
                {{ t('KANBAN.PRODUCT_ADD') }}
              </button>
            </div>
          </div>
        </div>
        <div class="grid grid-cols-1 gap-4 min-[380px]:grid-cols-2">
          <label
            class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
          >
            {{ t('KANBAN.DEAL_SOURCE') }}
            <select
              v-model="form.source"
              class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            >
              <option value="inbound">{{ t('KANBAN.DEAL_SOURCE_INBOUND') }}</option>
              <option value="outbound">{{ t('KANBAN.DEAL_SOURCE_OUTBOUND') }}</option>
              <option value="other">{{ t('KANBAN.DEAL_SOURCE_OTHER') }}</option>
            </select>
          </label>
          <label
            class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
          >
            {{ t('KANBAN.CONTACT_TYPE') }}
            <select
              v-model="form.contact_type"
              class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            >
              <option value="individual">{{ t('KANBAN.CONTACT_TYPE_INDIVIDUAL') }}</option>
              <option value="company">{{ t('KANBAN.CONTACT_TYPE_COMPANY') }}</option>
            </select>
          </label>
        </div>
        <Input
          v-if="form.contact_type === 'company'"
          v-model="form.company_name"
          :label="t('KANBAN.COMPANY_NAME')"
          :placeholder="t('KANBAN.COMPANY_NAME_PLACEHOLDER')"
        />
        <div
          v-if="customFieldDefinitions.length > 0"
          class="flex flex-col gap-4 border-t border-slate-200 pt-4 dark:border-slate-700"
        >
          <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
            {{ t('KANBAN.CUSTOM_FIELDS') }}
          </h3>
          <DealCustomFieldInputs
            :definitions="customFieldDefinitions"
            :values="form.custom_attributes"
            @change="onCustomFieldChange"
          />
        </div>
        <div class="grid grid-cols-1 gap-4 min-[380px]:grid-cols-2">
          <label
            class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
          >
            {{ t('KANBAN.STATUS') }}
            <select
              v-model="form.status"
              class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            >
              <option
                v-for="option in statusOptions"
                :key="option.value"
                :value="option.value"
              >
                {{ option.label }}
              </option>
            </select>
          </label>
          <div
            v-if="form.status === 'lost'"
            ref="lostReasonSectionRef"
            class="flex flex-col gap-2"
          >
            <label
              class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
            >
              {{ t('KANBAN.LOST_REASON') }}
              <select
                v-model="lostReasonOption"
                class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              >
                <option value="">{{ t('KANBAN.LOST_REASON_PLACEHOLDER') }}</option>
                <option
                  v-for="option in LOST_REASON_OPTIONS"
                  :key="option"
                  :value="option"
                >
                  {{ option === 'Outro' ? t('KANBAN.LOST_REASON_OTHER') : option }}
                </option>
              </select>
            </label>
            <Input
              v-if="lostReasonOption === 'Outro'"
              v-model="lostReasonOther"
              :placeholder="t('KANBAN.LOST_REASON_OTHER_PLACEHOLDER')"
            />
          </div>
        </div>

        <div
          v-if="deal.conversation?.display_id"
          class="border-t border-slate-200 pt-4 dark:border-slate-700"
        >
          <router-link
            :to="{
              name: 'inbox_conversation',
              params: { conversation_id: deal.conversation.display_id },
            }"
            class="inline-flex items-center gap-2 rounded-lg border border-slate-300 px-3 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:text-slate-200 dark:hover:bg-slate-800"
          >
            <span :class="conversationIcon" class="text-base" />
            {{ t('KANBAN.OPEN_CONVERSATION') }}
          </router-link>
        </div>

        <div class="border-t border-slate-200 pt-4 dark:border-slate-700">
          <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
            {{ t('KANBAN.NOTES') }}
          </h3>
          <div class="mt-2 flex flex-col gap-2">
            <textarea
              v-model="newNoteBody"
              rows="2"
              class="w-full rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
              :placeholder="t('KANBAN.NOTE_PLACEHOLDER')"
            />
            <div>
              <button
                type="button"
                class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600"
                @click="addNote"
              >
                {{ t('KANBAN.ADD_NOTE') }}
              </button>
            </div>
          </div>
          <ul v-if="notes.length > 0" class="mt-3 flex flex-col gap-2">
            <li
              v-for="note in notes"
              :key="note.id"
              class="rounded-lg bg-slate-50 px-3 py-2 text-sm dark:bg-slate-800"
            >
              <div
                v-if="editingNoteId === note.id"
                class="flex flex-col gap-2"
              >
                <textarea
                  v-model="editingNoteBody"
                  rows="2"
                  class="w-full rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
                />
                <div class="flex gap-2">
                  <button
                    type="button"
                    class="text-xs font-medium text-green-600 hover:underline"
                    @click="saveEditNote(note)"
                  >
                    {{ t('KANBAN.SAVE') }}
                  </button>
                  <button
                    type="button"
                    class="text-xs font-medium text-slate-500 hover:underline dark:text-slate-400"
                    @click="editingNoteId = null"
                  >
                    {{ t('KANBAN.CANCEL') }}
                  </button>
                </div>
              </div>
              <template v-else>
                <p class="whitespace-pre-wrap text-slate-800 dark:text-slate-100">
                  {{ note.body }}
                </p>
                <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
                  {{ note.user?.name || '' }} ·
                  {{ formatDateTime(note.created_at) }}
                  <span v-if="note.updated_at !== note.created_at">
                    · {{ t('KANBAN.EDITED') }}
                  </span>
                </p>
                <div class="mt-1 flex gap-3">
                  <button
                    type="button"
                    class="text-xs font-medium text-slate-600 hover:underline dark:text-slate-300"
                    @click="startEditNote(note)"
                  >
                    {{ t('KANBAN.EDIT') }}
                  </button>
                  <button
                    type="button"
                    class="text-xs font-medium text-red-600 hover:underline"
                    @click="onRequestDeleteNote(note)"
                  >
                    {{ t('KANBAN.DELETE') }}
                  </button>
                </div>
              </template>
            </li>
          </ul>
          <p v-else class="mt-3 text-sm text-slate-400 dark:text-slate-500">
            {{ t('KANBAN.NO_NOTES') }}
          </p>
        </div>

        <div ref="tasksSectionRef" class="border-t border-slate-200 pt-4 dark:border-slate-700">
          <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
            {{ t('KANBAN.TASKS') }}
          </h3>
          <div class="mt-2 flex flex-col gap-2">
            <div class="flex flex-col gap-2 min-[480px]:flex-row">
              <Input
                ref="taskTitleRef"
                v-model="newTask.title"
                class="min-w-0 flex-1"
                :placeholder="t('KANBAN.TASK_TITLE_PLACEHOLDER')"
                @keyup.enter="saveTask"
              />
              <input
                v-model="newTask.scheduled_at"
                type="datetime-local"
                class="w-full min-w-0 rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100 min-[480px]:w-auto"
              />
            </div>
            <div class="flex items-center gap-2">
              <label
                class="flex items-center gap-1 text-sm font-medium text-slate-700 dark:text-slate-200"
              >
                {{ t('KANBAN.TASK_TYPE') }}
                <select
                  v-model="newTask.schedule_type"
                  class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
                >
                  <option value="reminder">
                    {{ t('KANBAN.TASK_TYPE_REMINDER') }}
                  </option>
                  <option value="message">
                    {{ t('KANBAN.TASK_TYPE_MESSAGE') }}
                  </option>
                </select>
              </label>
              <button
                v-if="editingTaskId"
                type="button"
                class="text-xs font-medium text-slate-500 hover:underline dark:text-slate-400"
                @click="cancelEditTask"
              >
                {{ t('KANBAN.CANCEL') }}
              </button>
            </div>
            <div v-if="newTask.schedule_type === 'message'">
              <textarea
                v-model="newTask.message_content"
                rows="2"
                class="w-full rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
                :placeholder="t('KANBAN.TASK_MESSAGE_PLACEHOLDER')"
              />
              <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
                {{ t('KANBAN.TASK_MESSAGE_HELP') }}
              </p>
            </div>
            <div>
              <button
                type="button"
                class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600"
                @click="saveTask"
              >
                {{ editingTaskId ? t('KANBAN.SAVE') : t('KANBAN.NEW_TASK') }}
              </button>
            </div>
            <p
              v-if="showNextTaskHint"
              class="rounded-lg bg-amber-50 px-3 py-2 text-xs font-medium text-amber-800 dark:bg-amber-900/40 dark:text-amber-200"
            >
              {{ t('KANBAN.NEXT_TASK_HINT') }}
            </p>
          </div>
          <ul
            v-if="pendingTasks.length > 0 || doneTasks.length > 0"
            class="mt-3 flex flex-col gap-2"
          >
            <li
              v-for="event in [...pendingTasks, ...doneTasks]"
              :key="event.id"
              class="flex items-center justify-between gap-2 rounded-lg px-3 py-2 text-sm"
              :class="
                highlightTasks && !event.done
                  ? 'bg-amber-50 ring-1 ring-amber-400 dark:bg-amber-900/40 dark:ring-amber-600'
                  : 'bg-slate-50 dark:bg-slate-800'
              "
            >
              <span :class="event.done ? 'text-slate-400 line-through dark:text-slate-500' : ''">
                {{ event.title }}
                <span
                  v-if="event.schedule_type === 'message'"
                  class="ml-1 rounded-full bg-blue-100 px-2 py-0.5 text-xs font-medium text-blue-800 dark:bg-blue-900/60 dark:text-blue-200"
                >
                  {{ t('KANBAN.TASK_TYPE_MESSAGE') }}
                </span>
                <span
                  v-if="event.scheduled_at"
                  class="text-xs text-slate-500 dark:text-slate-400"
                >
                  · {{ formatDateTime(event.scheduled_at) }}
                </span>
                <span
                  v-if="event.message_content"
                  class="block truncate text-xs text-slate-500 dark:text-slate-400"
                >
                  {{ event.message_content }}
                </span>
              </span>
              <span class="flex shrink-0 gap-2">
                <button
                  type="button"
                  class="text-xs font-medium text-slate-600 hover:underline dark:text-slate-300"
                  @click="startEditTask(event)"
                >
                  {{ t('KANBAN.EDIT') }}
                </button>
                <button
                  type="button"
                  class="text-xs font-medium text-green-600 hover:underline"
                  @click="toggleTaskDone(event)"
                >
                  {{ event.done ? t('KANBAN.DONE') : t('KANBAN.MARK_AS_DONE') }}
                </button>
                <button
                  type="button"
                  class="text-xs font-medium text-red-600 hover:underline"
                  @click="deleteTask(event)"
                >
                  {{ t('KANBAN.DELETE') }}
                </button>
              </span>
            </li>
          </ul>
          <p v-else class="mt-3 text-sm text-slate-400 dark:text-slate-500">
            {{ t('KANBAN.NO_TASK') }}
          </p>
        </div>

        <div class="border-t border-slate-200 pt-4 dark:border-slate-700">
          <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
            {{ t('KANBAN.HISTORY') }}
          </h3>
          <ul
            v-if="historyEvents.length > 0"
            class="mt-3 flex flex-col gap-2"
          >
            <li
              v-for="event in historyEvents"
              :key="event.id"
              class="rounded-lg bg-slate-100 px-3 py-2 text-sm"
            >
              <p class="text-slate-800">{{ event.title }}</p>
              <p class="mt-1 text-xs text-slate-500">
                {{ formatDateTime(event.created_at) }}
              </p>
            </li>
          </ul>
          <p v-else class="mt-3 text-sm text-slate-400 dark:text-slate-500">
            {{ t('KANBAN.NO_HISTORY') }}
          </p>
        </div>
      </div>
    </div>
    <Dialog
      ref="confirmDialogRef"
      type="alert"
      :title="t('KANBAN.DELETE_NOTE')"
      :description="t('KANBAN.DELETE_NOTE_CONFIRM')"
      :confirm-button-label="t('KANBAN.DELETE')"
      @confirm="onConfirmDeleteNote"
    />
    <Dialog
      ref="confirmDeleteDealRef"
      type="alert"
      :title="t('KANBAN.DELETE_DEAL')"
      :description="t('KANBAN.DELETE_DEAL_CONFIRM')"
      :confirm-button-label="t('KANBAN.DELETE')"
      @confirm="onConfirmDeleteDeal"
    />
  </div>
</template>
