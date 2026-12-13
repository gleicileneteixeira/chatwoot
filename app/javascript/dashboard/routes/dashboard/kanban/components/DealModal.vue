<script setup>
import { ref, computed, onMounted, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { debounce } from '@chatwoot/utils';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ContactAPI from 'dashboard/api/contacts';
import DealCustomFieldInputs from './DealCustomFieldInputs.vue';

// Este modal só cria negócio novo. Editar um negócio existente é papel da
// gaveta lateral (DealDrawer), aberta ao clicar no card no Kanban.
const props = defineProps({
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
  prefilledContactId: {
    type: [Number, String],
    default: null,
  },
  prefilledConversationId: {
    type: [Number, String],
    default: null,
  },
  // Origem do funil: negócio novo aqui já nasce com esta origem.
  pipelineSource: {
    type: String,
    default: null,
  },
});

const emit = defineEmits(['close', 'saved']);

const { t } = useI18n();
const store = useStore();
const dialogRef = ref(null);

const form = ref({
  name: '',
  stage_id: props.stages[0]?.id || null,
  priority_level: 'none',
  amount: '',
  expected_close_at: '',
  source: props.pipelineSource || 'other',
  contact_type: 'individual',
  company_name: '',
  contact_id: props.prefilledContactId || null,
  custom_attributes: {},
  // O campo mostra o número da conversa que aparece na tela (display_id),
  // não o id interno — o servidor traduz antes de salvar.
  conversation_id: props.prefilledConversationId || '',
  value_mode: 'manual',
  selectedProductIds: [],
});
const contactQuery = ref('');
const selectedContactName = ref('');
const selectedContact = ref(null);
const contactResults = ref([]);
const showContactResults = ref(false);
const isSaving = ref(false);

const priorityOptions = [
  { value: 'none', label: t('KANBAN.PRIORITY_NONE') },
  { value: 'low', label: t('KANBAN.PRIORITY_LOW') },
  { value: 'medium', label: t('KANBAN.PRIORITY_MEDIUM') },
  { value: 'high', label: t('KANBAN.PRIORITY_HIGH') },
];

const sourceOptions = [
  { value: 'inbound', label: t('KANBAN.DEAL_SOURCE_INBOUND') },
  { value: 'outbound', label: t('KANBAN.DEAL_SOURCE_OUTBOUND') },
  { value: 'other', label: t('KANBAN.DEAL_SOURCE_OTHER') },
];

const contactTypeOptions = [
  { value: 'individual', label: t('KANBAN.CONTACT_TYPE_INDIVIDUAL') },
  { value: 'company', label: t('KANBAN.CONTACT_TYPE_COMPANY') },
];

const valueModeOptions = [
  { value: 'manual', label: t('KANBAN.PRODUCT_VALUE_MODE_MANUAL') },
  {
    value: 'products_sum',
    label: t('KANBAN.PRODUCT_VALUE_MODE_PRODUCTS_SUM'),
  },
];

const products = computed(() =>
  store.getters['kanban/getProducts'].filter(product => product.active)
);

// Nomes dos atributos do contato, como aparecem nas configurações de
// atributos (sem definição, mostra a chave do atributo).
const contactAttributeDefinitions = computed(
  () => store.getters['attributes/getContactAttributes']
);

// Atributos preenchidos do contato escolhido, com o nome de exibição.
const filledContactAttributes = computed(() => {
  const customAttributes = selectedContact.value?.custom_attributes || {};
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
    !!selectedContact.value?.phone_number ||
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

const formatPrice = cents => {
  return new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format((cents || 0) / 100);
};

const toggleProduct = productId => {
  const selected = form.value.selectedProductIds;
  const index = selected.indexOf(productId);
  if (index > -1) selected.splice(index, 1);
  else selected.push(productId);
};

onMounted(async () => {
  dialogRef.value?.open?.();
  if (products.value.length === 0) {
    try {
      await store.dispatch('kanban/getProducts');
    } catch (error) {
      // Ignore error; products are optional
    }
  }
  if (contactAttributeDefinitions.value.length === 0) {
    store.dispatch('attributes/get');
  }
  if (props.prefilledContactId && !contactQuery.value) {
    try {
      const response = await ContactAPI.show(props.prefilledContactId);
      const contact = response.data.payload;
      if (contact?.name) {
        selectedContact.value = contact;
        contactQuery.value = contact.name;
        selectedContactName.value = contact.name;
        fillNameFromContact(contact.name);
      }
    } catch (error) {
      // Ignore error; the user can search for the contact manually
    }
  }
});

const searchContacts = debounce(async query => {
  if (!query || query.length < 2) {
    contactResults.value = [];
    return;
  }
  try {
    const response = await ContactAPI.search(query);
    contactResults.value = response.data.payload || [];
    showContactResults.value = true;
  } catch (error) {
    // Ignore error
  }
}, 300);

watch(contactQuery, value => {
  if (value && value !== selectedContactName.value) {
    form.value.contact_id = null;
    selectedContact.value = null;
    searchContacts(value);
  }
});

// O nome do negócio já vem com o nome do contato para ganhar tempo; o
// usuário pode apagar ou editar. Só preenche quando o campo está vazio
// ou ainda tem o nome do contato anterior (ou seja, não foi editado).
const fillNameFromContact = contactName => {
  const currentName = form.value.name.trim();
  if (!currentName || currentName === selectedContactName.value) {
    form.value.name = contactName;
  }
};

const selectContact = contact => {
  fillNameFromContact(contact.name);
  form.value.contact_id = contact.id;
  selectedContact.value = contact;
  contactQuery.value = contact.name;
  selectedContactName.value = contact.name;
  contactResults.value = [];
  showContactResults.value = false;
};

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
    contact_id: form.value.contact_id,
    pipeline_id: props.pipelineId,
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
  if (form.value.conversation_id) {
    payload.conversation_id = Number(form.value.conversation_id);
  }
  return payload;
};

const save = async () => {
  if (!form.value.name.trim() || !form.value.contact_id) {
    useAlert(t('KANBAN.API.ERROR'));
    return;
  }
  isSaving.value = true;
  try {
    const deal = await store.dispatch('kanban/createDeal', buildPayload());
    // Vincula os produtos escolhidos; se algum vínculo falhar, o negócio
    // já existe — avisa e segue, sem desfazer a criação.
    for (const productId of form.value.selectedProductIds) {
      try {
        await store.dispatch('kanban/addDealProduct', {
          dealId: deal.id,
          product_id: productId,
          quantity: 1,
        });
      } catch (error) {
        useAlert(t('KANBAN.API.ERROR'));
      }
    }
    useAlert(t('KANBAN.API.CREATE_SUCCESS'));
    emit('saved');
    dialogRef.value?.close?.();
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="edit"
    width="2xl"
    :overflow-y-auto="true"
    :title="t('KANBAN.NEW_DEAL')"
    :confirm-button-label="t('KANBAN.SAVE')"
    :is-loading="isSaving"
    @confirm="save"
    @close="$emit('close')"
  >
    <div class="flex flex-col gap-4 max-h-[70dvh] overflow-y-auto pr-1">
      <Input
        v-model="form.name"
        :label="t('KANBAN.DEAL_NAME')"
        :placeholder="t('KANBAN.DEAL_NAME_PLACEHOLDER')"
      />
      <div class="relative">
        <Input
          v-model="contactQuery"
          :label="t('KANBAN.CONTACT')"
          :placeholder="t('KANBAN.CONTACT_PLACEHOLDER')"
          @focus="showContactResults = contactResults.length > 0"
        />
        <ul
          v-if="showContactResults && contactResults.length > 0"
          class="absolute z-10 mt-1 max-h-48 w-full overflow-y-auto rounded-lg border border-slate-200 bg-white shadow-lg dark:border-slate-700 dark:bg-slate-800"
        >
          <li
            v-for="contact in contactResults"
            :key="contact.id"
            class="cursor-pointer px-3 py-2 text-sm hover:bg-slate-100 dark:hover:bg-slate-700"
            @click="selectContact(contact)"
          >
            {{ contact.name }}
            <span class="text-xs text-slate-500 dark:text-slate-400">{{ contact.email }}</span>
          </li>
        </ul>
      </div>
      <div
        v-if="hasContactDetails"
        class="flex flex-col gap-2 border-t border-slate-200 pt-4 dark:border-slate-700"
      >
        <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.CONTACT') }}
        </h3>
        <dl class="flex flex-col gap-1.5">
          <div
            v-if="selectedContact.phone_number"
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
              {{ selectedContact.phone_number }}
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
                copyContactValue('phone', selectedContact.phone_number)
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
        <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
          {{ t('KANBAN.STAGES') }}
          <select
            v-model="form.stage_id"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          >
            <option
              v-for="stage in stages"
              :key="stage.id"
              :value="stage.id"
            >
              {{ stage.name }}
            </option>
          </select>
        </label>
        <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
          {{ t('KANBAN.PRIORITY') }}
          <select
            v-model="form.priority_level"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          >
            <option
              v-for="option in priorityOptions"
              :key="option.value"
              :value="option.value"
            >
              {{ option.label }}
            </option>
          </select>
        </label>
      </div>
      <div class="grid grid-cols-1 gap-4 min-[380px]:grid-cols-2">
        <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
          {{ t('KANBAN.DEAL_SOURCE') }}
          <select
            v-model="form.source"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          >
            <option
              v-for="option in sourceOptions"
              :key="option.value"
              :value="option.value"
            >
              {{ option.label }}
            </option>
          </select>
        </label>
        <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
          {{ t('KANBAN.CONTACT_TYPE') }}
          <select
            v-model="form.contact_type"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          >
            <option
              v-for="option in contactTypeOptions"
              :key="option.value"
              :value="option.value"
            >
              {{ option.label }}
            </option>
          </select>
        </label>
      </div>
      <Input
        v-if="form.contact_type === 'company'"
        v-model="form.company_name"
        :label="t('KANBAN.COMPANY_NAME')"
        :placeholder="t('KANBAN.COMPANY_NAME_PLACEHOLDER')"
      />
      <div class="grid grid-cols-1 gap-4 min-[380px]:grid-cols-2">
        <Input
          v-model="form.amount"
          type="number"
          :label="t('KANBAN.AMOUNT')"
          min="0"
          :disabled="form.value_mode === 'products_sum'"
        />
        <Input
          v-model="form.conversation_id"
          type="number"
          :label="t('KANBAN.CONVERSATION_ID')"
          :message="t('KANBAN.CONVERSATION_ID_HELP')"
        />
      </div>
      <div class="flex flex-col gap-2 border-t border-slate-200 pt-4 dark:border-slate-700">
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
        <div v-if="products.length > 0" class="flex flex-col gap-1">
          <span class="text-sm font-medium text-slate-700 dark:text-slate-200">
            {{ t('KANBAN.PRODUCTS') }}
          </span>
          <label
            v-for="product in products"
            :key="product.id"
            class="flex cursor-pointer items-center gap-2 rounded-lg bg-slate-50 px-3 py-2 text-sm dark:bg-slate-800"
          >
            <input
              type="checkbox"
              :checked="form.selectedProductIds.includes(product.id)"
              @change="toggleProduct(product.id)"
            />
            <span class="text-slate-800 dark:text-slate-100">{{ product.name }}</span>
            <span class="text-xs text-slate-500 dark:text-slate-400">{{ formatPrice(product.amount) }}</span>
          </label>
        </div>
      </div>
      <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
        {{ t('KANBAN.EXPECTED_CLOSE_AT') }}
        <input
          v-model="form.expected_close_at"
          type="date"
          class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
        />
      </label>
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
    </div>
  </Dialog>
</template>
