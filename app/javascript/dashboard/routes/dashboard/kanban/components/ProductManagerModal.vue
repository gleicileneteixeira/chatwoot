<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

// Catálogo de produtos da conta (nome + valor). Vincular produtos ao
// negócio é opcional; quem não usa continua com o valor manual de hoje.
const emit = defineEmits(['close']);

const { t } = useI18n();
const store = useStore();
const dialogRef = ref(null);
const confirmDialogRef = ref(null);

const products = computed(() => store.getters['kanban/getProducts']);
const isSaving = ref(false);
const isLoading = ref(false);

const editingId = ref(null);
const form = ref({
  name: '',
  amount: '',
  description: '',
  active: true,
  track_stock: false,
  quantity_available: '',
  low_stock_threshold: '',
});
const confirmTitle = ref('');
const confirmDescription = ref('');
const confirmAction = ref(null);

const formatPrice = cents => {
  return new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format((cents || 0) / 100);
};

const resetForm = () => {
  editingId.value = null;
  form.value = {
    name: '',
    amount: '',
    description: '',
    active: true,
    track_stock: false,
    quantity_available: '',
    low_stock_threshold: '',
  };
};

const startNew = () => {
  resetForm();
};

const startEdit = product => {
  editingId.value = product.id;
  form.value = {
    name: product.name || '',
    amount: product.amount ? String(product.amount / 100) : '',
    description: product.description || '',
    active: product.active !== false,
    track_stock: product.track_stock === true,
    quantity_available:
      product.quantity_available === null ||
      product.quantity_available === undefined
        ? ''
        : String(product.quantity_available),
    low_stock_threshold:
      product.low_stock_threshold === null ||
      product.low_stock_threshold === undefined
        ? ''
        : String(product.low_stock_threshold),
  };
};

const saveProduct = async () => {
  if (!form.value.name.trim()) {
    useAlert(t('KANBAN.PRODUCT_SAVE_ERROR'));
    return;
  }
  const quantityAvailable =
    form.value.quantity_available === ''
      ? null
      : Number(form.value.quantity_available);
  const lowStockThreshold =
    form.value.low_stock_threshold === ''
      ? null
      : Number(form.value.low_stock_threshold);
  if (
    (quantityAvailable !== null && quantityAvailable < 0) ||
    (lowStockThreshold !== null && lowStockThreshold < 0)
  ) {
    useAlert(t('KANBAN.PRODUCT_STOCK_INVALID'));
    return;
  }
  const payload = {
    name: form.value.name.trim(),
    description: form.value.description.trim(),
    amount: Math.round(Number(form.value.amount || 0) * 100),
    active: form.value.active,
    track_stock: form.value.track_stock,
    quantity_available: quantityAvailable,
    low_stock_threshold: lowStockThreshold,
  };
  isSaving.value = true;
  try {
    if (editingId.value) {
      await store.dispatch('kanban/updateProduct', {
        id: editingId.value,
        ...payload,
      });
    } else {
      await store.dispatch('kanban/createProduct', payload);
    }
    resetForm();
  } catch (error) {
    useAlert(error.message || t('KANBAN.PRODUCT_SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const askDelete = product => {
  confirmTitle.value = t('KANBAN.PRODUCT_DELETE_CONFIRM');
  confirmDescription.value = product.name;
  confirmAction.value = async () => {
    try {
      await store.dispatch('kanban/deleteProduct', product.id);
    } catch (error) {
      useAlert(t('KANBAN.PRODUCT_DELETE_IN_USE'));
      throw error;
    }
  };
  confirmDialogRef.value?.open?.();
};

const onConfirmDialog = async () => {
  const action = confirmAction.value;
  confirmAction.value = null;
  if (!action) return;
  try {
    await action();
    confirmDialogRef.value?.close?.();
  } catch (error) {
    // A mensagem de erro já foi mostrada; só fecha o diálogo.
    confirmDialogRef.value?.close?.();
  }
};

onMounted(async () => {
  dialogRef.value?.open?.();
  isLoading.value = products.value.length === 0;
  try {
    await store.dispatch('kanban/getProducts');
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    isLoading.value = false;
  }
});
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="edit"
    width="2xl"
    :overflow-y-auto="true"
    :title="t('KANBAN.PRODUCTS')"
    :show-confirm-button="false"
    @close="$emit('close')"
  >
    <div class="flex flex-col gap-6 max-h-[70dvh] overflow-y-auto pr-1">
      <p class="text-sm text-slate-500 dark:text-slate-400">
        {{ t('KANBAN.PRODUCTS_HELP') }}
      </p>

      <section class="flex flex-col gap-3">
        <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.PRODUCTS') }}
        </h3>
        <p
          v-if="!isLoading && products.length === 0"
          class="text-sm text-slate-400 dark:text-slate-500"
        >
          {{ t('KANBAN.PRODUCT_EMPTY') }}
        </p>
        <ul v-else class="flex flex-col gap-2">
          <li
            v-for="product in products"
            :key="product.id"
            class="flex items-center justify-between gap-2 rounded-lg bg-slate-50 px-3 py-2 text-sm dark:bg-slate-800"
          >
            <div class="min-w-0">
              <p class="truncate font-medium text-slate-800 dark:text-slate-100">
                {{ product.name }}
                <span
                  v-if="!product.active"
                  class="ml-1 rounded-full bg-slate-200 px-2 py-0.5 text-xs text-slate-500 dark:bg-slate-700 dark:text-slate-400"
                >
                  {{ t('KANBAN.INACTIVE') }}
                </span>
                <span
                  v-if="product.track_stock && product.out_of_stock"
                  class="ml-1 rounded-full bg-red-100 px-2 py-0.5 text-xs font-medium text-red-700 dark:bg-red-900/50 dark:text-red-200"
                >
                  {{ t('KANBAN.PRODUCT_STOCK_OUT') }}
                </span>
                <span
                  v-else-if="product.track_stock && product.low_stock"
                  class="ml-1 rounded-full bg-amber-100 px-2 py-0.5 text-xs font-medium text-amber-700 dark:bg-amber-900/50 dark:text-amber-200"
                >
                  {{ t('KANBAN.PRODUCT_STOCK_LOW') }}
                </span>
              </p>
              <p class="text-xs text-slate-500 dark:text-slate-400">
                {{ formatPrice(product.amount) }}
                <span v-if="product.track_stock">
                  ·
                  {{
                    t('KANBAN.PRODUCT_STOCK_AVAILABLE', {
                      count: product.quantity_available ?? 0,
                    })
                  }}
                </span>
                <span v-if="product.description"> · {{ product.description }}</span>
              </p>
            </div>
            <div class="flex shrink-0 gap-2">
              <button
                type="button"
                class="text-xs font-medium text-slate-600 hover:underline dark:text-slate-300"
                @click="startEdit(product)"
              >
                {{ t('KANBAN.PRODUCT_EDIT') }}
              </button>
              <button
                type="button"
                class="text-xs font-medium text-red-600 hover:underline"
                @click="askDelete(product)"
              >
                {{ t('KANBAN.PRODUCT_DELETE') }}
              </button>
            </div>
          </li>
        </ul>
      </section>

      <section
        class="flex flex-col gap-3 border-t border-slate-200 pt-4 dark:border-slate-700"
      >
        <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
          {{
            editingId ? t('KANBAN.PRODUCT_EDIT') : t('KANBAN.PRODUCT_NEW')
          }}
        </h3>
        <Input
          v-model="form.name"
          :label="t('KANBAN.PRODUCT_NAME')"
          :placeholder="t('KANBAN.PRODUCT_NAME_PLACEHOLDER')"
        />
        <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <Input
            v-model="form.amount"
            type="number"
            min="0"
            :label="t('KANBAN.PRODUCT_PRICE')"
            :placeholder="t('KANBAN.PRODUCT_PRICE_PLACEHOLDER')"
          />
          <div class="flex items-end justify-between gap-2 pb-2">
            <label
              class="text-sm font-medium text-slate-700 dark:text-slate-200"
            >
              {{ t('KANBAN.PRODUCT_ACTIVE') }}
            </label>
            <Switch v-model="form.active" />
          </div>
        </div>
        <div class="flex items-start justify-between gap-3">
          <div class="min-w-0">
            <label
              class="text-sm font-medium text-slate-700 dark:text-slate-200"
            >
              {{ t('KANBAN.PRODUCT_STOCK_TRACK') }}
            </label>
            <p class="text-xs text-slate-500 dark:text-slate-400">
              {{ t('KANBAN.PRODUCT_STOCK_TRACK_HELP') }}
            </p>
          </div>
          <Switch v-model="form.track_stock" class="shrink-0" />
        </div>
        <div
          v-if="form.track_stock"
          class="grid grid-cols-1 gap-4 sm:grid-cols-2"
        >
          <Input
            v-model="form.quantity_available"
            type="number"
            min="0"
            step="1"
            :label="t('KANBAN.PRODUCT_STOCK_QUANTITY')"
            :placeholder="t('KANBAN.PRODUCT_STOCK_QUANTITY_PLACEHOLDER')"
          />
          <div>
            <Input
              v-model="form.low_stock_threshold"
              type="number"
              min="0"
              step="1"
              :label="t('KANBAN.PRODUCT_STOCK_LOW_THRESHOLD')"
              :placeholder="t('KANBAN.PRODUCT_STOCK_LOW_THRESHOLD_PLACEHOLDER')"
            />
            <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
              {{ t('KANBAN.PRODUCT_STOCK_LOW_THRESHOLD_HELP') }}
            </p>
          </div>
        </div>
        <Input
          v-model="form.description"
          :label="t('KANBAN.PRODUCT_DESCRIPTION')"
          :placeholder="t('KANBAN.PRODUCT_DESCRIPTION_PLACEHOLDER')"
        />
        <div class="flex gap-2">
          <button
            type="button"
            :disabled="isSaving"
            class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
            @click="saveProduct"
          >
            {{ t('KANBAN.SAVE') }}
          </button>
          <button
            v-if="editingId"
            type="button"
            class="rounded-lg border border-slate-300 px-3 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:text-slate-200 dark:hover:bg-slate-700"
            @click="resetForm"
          >
            {{ t('KANBAN.CANCEL') }}
          </button>
        </div>
      </section>
    </div>
    <Dialog
      ref="confirmDialogRef"
      type="alert"
      :title="confirmTitle"
      :description="confirmDescription"
      :confirm-button-label="t('KANBAN.DELETE')"
      @confirm="onConfirmDialog"
    />
  </Dialog>
</template>
