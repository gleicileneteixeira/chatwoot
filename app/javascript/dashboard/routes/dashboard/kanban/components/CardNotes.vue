<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { vOnClickOutside } from '@vueuse/components';
import { useAlert } from 'dashboard/composables';
import ContactAPI from 'dashboard/api/contacts';
import MessageApi from 'dashboard/api/inbox/message';
import { dynamicTime } from 'shared/helpers/timeHelper';
import ContactNoteItem from 'next/Contacts/ContactsSidebar/components/ContactNoteItem.vue';
import { mergeCardNotes } from './cardNotesMerge';

// Notas do contato: a MESMA nota nos três lugares (Conversas,
// Leads e Negócios) e no painel do contato, porque todas leem e
// escrevem no mesmo lugar (contactNotes, por contato). Sem tabela
// nova, sem migration. O símbolo de bloco de notas fica na frente
// do card; clicar abre o painel com as notas e o campo para
// adicionar mais, sem abrir a conversa.
const props = defineProps({
  contactId: {
    type: [String, Number],
    default: null,
  },
  buttonClass: {
    type: String,
    default: 'size-9',
  },
  // Dentro da gavetinha de ações (Conversas): sem botão próprio,
  // o painel já nasce aberto dentro do painel da gavetinha e o
  // fechar avisa quem chamou. Leads/Negócios seguem com o
  // bloquinho na frente do card, como sempre.
  embedded: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['close']);

const { t } = useI18n();
const store = useStore();

const open = ref(props.embedded);
const loaded = ref(false);
const loading = ref(false);
const saving = ref(false);
const error = ref('');
const draft = ref('');
// Notas privadas das conversas do contato: entram na mesma relação,
// marcadas como privada, porque o lembrete do histórico e a
// informação do contato fazem sentido juntos. Só leitura aqui;
// adicionar continua sendo nota do contato.
const privateNotes = ref([]);

const contactNotes = computed(() => {
  if (!props.contactId) return [];
  return (
    store.getters['contactNotes/getAllNotesByContactId'](props.contactId) ||
    []
  );
});
const notes = computed(() =>
  mergeCardNotes(contactNotes.value, privateNotes.value)
);
const currentUser = computed(() => store.getters.getCurrentUser);
const writtenBy = note =>
  note?.user?.id === currentUser.value?.id
    ? t('CONTACTS_LAYOUT.SIDEBAR.NOTES.YOU')
    : note?.user?.name || t('CONVERSATION.BOT');

const loadPrivateNotes = async () => {
  const { data } = await ContactAPI.getConversations(props.contactId);
  const conversations = (data?.payload || []).slice(0, 10);
  const pages = await Promise.all(
    conversations.map(conversation =>
      MessageApi.getPreviousMessages({ conversationId: conversation.id })
        .then(response =>
          (response.data?.payload || [])
            .filter(message => message.private && message.content)
            .map(message => ({
              ...message,
              conversationId: conversation.id,
            }))
        )
        .catch(() => [])
    )
  );
  // Substitui a lista inteira: recarregar nunca duplica.
  privateNotes.value = pages.flat();
};

const load = async () => {
  if (!props.contactId || loading.value) return;
  loading.value = true;
  error.value = '';
  try {
    await Promise.all([
      store.dispatch('contactNotes/get', { contactId: props.contactId }),
      loadPrivateNotes(),
    ]);
    loaded.value = true;
  } catch {
    error.value = t('KANBAN.API.ERROR');
  } finally {
    loading.value = false;
  }
};

const toggle = () => {
  open.value = !open.value;
  // Recarrega a cada abertura para a nota privada nova entrar;
  // a lista é refeita do zero, sem duplicar.
  if (open.value) load();
};

const close = () => {
  open.value = false;
  emit('close');
};

// Embutido na gavetinha: já abre carregando, igual ao clique no
// bloquinho dos Leads/Negócios.
onMounted(() => {
  if (props.embedded) load();
});

const addNote = async () => {
  const content = draft.value.trim();
  if (!content || saving.value || !props.contactId) return;
  saving.value = true;
  error.value = '';
  try {
    await store.dispatch('contactNotes/create', {
      contactId: props.contactId,
      content,
    });
    draft.value = '';
    loaded.value = true;
  } catch {
    error.value = t('KANBAN.API.ERROR');
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    saving.value = false;
  }
};

const deleteNote = async noteId => {
  if (!window.confirm(t('KANBAN.DELETE_NOTE_CONFIRM'))) return;
  try {
    await store.dispatch('contactNotes/delete', {
      contactId: props.contactId,
      noteId,
    });
  } catch {
    error.value = t('KANBAN.API.ERROR');
    useAlert(t('KANBAN.API.ERROR'));
  }
};
</script>

<template>
  <span v-if="contactId" class="relative shrink-0">
    <button
      v-if="!embedded"
      type="button"
      class="leads-no-drag relative flex items-center justify-center rounded-lg text-amber-500 transition hover:bg-amber-100 dark:text-amber-400 dark:hover:bg-amber-500/20"
      :class="buttonClass"
      :aria-label="t('KANBAN.NOTES')"
      :title="t('KANBAN.NOTES')"
      :aria-expanded="open"
      @pointerdown.stop
      @mousedown.stop
      @touchstart.stop
      @click.stop="toggle"
    >
      <span class="i-lucide-notebook-pen text-lg" />
      <span
        v-if="notes.length"
        class="absolute -right-0.5 -top-0.5 flex h-4 min-w-4 items-center justify-center rounded-full bg-amber-500 px-1 text-[10px] font-semibold leading-none text-white"
      >
        {{ notes.length }}
      </span>
    </button>
    <!-- Painel sobre o card (não empurra a coluna): lista as notas
      do contato e adiciona mais, igual nos três lugares. -->
    <div
      v-if="open"
      v-on-click-outside="() => !embedded && close()"
      class="flex max-h-80 flex-col"
      :class="
        embedded
          ? 'w-full p-1.5'
          : 'absolute right-0 top-full z-50 mt-1 w-72 max-w-[calc(100vw-2rem)] rounded-xl border border-slate-200 bg-white p-3 shadow-xl dark:border-slate-600 dark:bg-slate-800'
      "
      @click.stop
      @pointerdown.stop
      @mousedown.stop
      @touchstart.stop
      @keydown.esc.stop="close"
    >
      <div class="mb-2 flex items-center justify-between gap-2">
        <p
          class="flex items-center gap-1.5 text-sm font-semibold text-slate-900 dark:text-white"
        >
          <span class="i-lucide-notebook-pen text-base text-amber-500" />
          {{ t('KANBAN.NOTES') }}
        </p>
        <button
          type="button"
          class="flex size-7 items-center justify-center rounded-md text-slate-400 hover:bg-slate-100 hover:text-slate-600 dark:hover:bg-slate-700 dark:hover:text-slate-200"
          :aria-label="t('KANBAN.CANCEL')"
          @click.stop="close"
        >
          <span class="i-lucide-x text-base" />
        </button>
      </div>
      <p
        v-if="error"
        class="mb-2 rounded-md bg-red-50 px-2 py-1.5 text-xs font-medium text-red-600 dark:bg-red-500/10 dark:text-red-400"
        role="alert"
      >
        {{ error }}
      </p>
      <div class="min-h-0 flex-1 overflow-y-auto">
        <p
          v-if="loading"
          class="py-4 text-center text-sm text-slate-400 dark:text-slate-500"
        >
          <span class="i-lucide-loader-circle animate-spin text-base" />
        </p>
        <template v-else-if="notes.length">
          <template
            v-for="item in notes"
            :key="`${item.kind}-${item.note.id}`"
          >
            <ContactNoteItem
              v-if="item.kind === 'contact'"
              class="py-2.5 last-of-type:border-b-0"
              :note="item.note"
              :written-by="writtenBy(item.note)"
              allow-delete
              collapsible
              @delete="deleteNote"
            />
            <div
              v-else
              class="flex flex-col gap-1 border-b border-slate-200 py-2.5 last-of-type:border-b-0 dark:border-slate-700"
            >
              <div class="flex flex-wrap items-center gap-1.5 text-xs">
                <span
                  class="rounded-full bg-amber-100 px-1.5 py-0.5 font-semibold text-amber-700 dark:bg-amber-500/20 dark:text-amber-300"
                >
                  {{ t('KANBAN.PRIVATE_NOTE') }} ·
                  {{ t('KANBAN.CONVERSATION_REF', { id: item.note.conversationId }) }}
                </span>
                <span class="font-medium text-slate-700 dark:text-slate-200">
                  {{ item.note.sender?.name || t('CONVERSATION.BOT') }}
                </span>
                <span class="text-slate-400 dark:text-slate-500">
                  {{ dynamicTime(item.note.created_at) }}
                </span>
              </div>
              <p
                class="mb-0 whitespace-pre-wrap text-sm leading-relaxed text-slate-800 dark:text-slate-100"
              >
                {{ item.note.content }}
              </p>
            </div>
          </template>
        </template>
        <p
          v-else
          class="py-4 text-center text-sm text-slate-400 dark:text-slate-500"
        >
          {{ t('KANBAN.NO_NOTES') }}
        </p>
      </div>
      <form class="mt-2 flex flex-col gap-2" @submit.prevent="addNote">
        <textarea
          v-model="draft"
          rows="2"
          class="max-h-24 min-h-11 w-full resize-y rounded-md border border-slate-300 bg-white px-2 py-1.5 text-sm text-slate-900 outline-none focus:border-amber-500 dark:border-slate-600 dark:bg-slate-900 dark:text-slate-100"
          :placeholder="t('KANBAN.NOTE_PLACEHOLDER')"
          :aria-label="t('KANBAN.ADD_NOTE')"
          @keydown.ctrl.enter.prevent="addNote"
          @keydown.meta.enter.prevent="addNote"
        />
        <button
          type="submit"
          class="flex min-h-9 items-center justify-center gap-1.5 rounded-md bg-amber-500 px-3 text-sm font-medium text-white transition hover:bg-amber-600 disabled:opacity-50"
          :disabled="saving || !draft.trim()"
        >
          <span class="i-lucide-plus text-base" />
          {{ t('KANBAN.ADD_NOTE') }}
        </button>
      </form>
    </div>
  </span>
</template>
