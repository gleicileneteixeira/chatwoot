<script setup>
import { ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import DealLostReasonsAPI from 'dashboard/api/dealLostReasons';

// Motivos de perda da conta: cadastrar, editar e desativar. Desativado
// some da lista ao marcar perdido, mas o histórico e o placar ficam.
const emit = defineEmits(['close']);

const { t } = useI18n();
const dialogRef = ref(null);
const confirmDialogRef = ref(null);
const reasons = ref([]);
const isLoading = ref(false);
const isSaving = ref(false);
const editingId = ref(null);
const form = ref({ name: '', active: true });
const reasonToDelete = ref(null);

const loadReasons = async () => {
  isLoading.value = true;
  try {
    const { data } = await DealLostReasonsAPI.get();
    reasons.value = data.payload || [];
  } catch {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const resetForm = () => {
  editingId.value = null;
  form.value = { name: '', active: true };
};

const startEdit = reason => {
  editingId.value = reason.id;
  form.value = { name: reason.name || '', active: reason.active !== false };
};

const saveReason = async () => {
  if (!form.value.name.trim()) {
    useAlert(t('KANBAN.LOST_REASON_SAVE_ERROR'));
    return;
  }
  isSaving.value = true;
  try {
    const payload = { name: form.value.name.trim(), active: form.value.active };
    if (editingId.value) {
      await DealLostReasonsAPI.update(editingId.value, payload);
    } else {
      await DealLostReasonsAPI.create(payload);
    }
    resetForm();
    await loadReasons();
  } catch (error) {
    useAlert(error?.response?.data?.message || t('KANBAN.LOST_REASON_SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const toggleActive = async reason => {
  try {
    await DealLostReasonsAPI.update(reason.id, { active: !reason.active });
    await loadReasons();
  } catch {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const askDelete = reason => {
  reasonToDelete.value = reason;
  confirmDialogRef.value?.open?.();
};

const onConfirmDelete = async () => {
  try {
    await DealLostReasonsAPI.delete(reasonToDelete.value.id);
    if (editingId.value === reasonToDelete.value.id) resetForm();
    await loadReasons();
  } catch {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    reasonToDelete.value = null;
    confirmDialogRef.value?.close?.();
  }
};

onMounted(() => {
  dialogRef.value?.open?.();
  loadReasons();
});
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="edit"
    width="2xl"
    :overflow-y-auto="true"
    :title="t('KANBAN.LOST_REASONS')"
    :show-confirm-button="false"
    @close="emit('close')"
  >
    <div class="flex max-h-[70dvh] flex-col gap-6 overflow-y-auto pr-1">
      <p class="text-sm text-slate-500 dark:text-slate-400">
        {{ t('KANBAN.LOST_REASONS_HELP') }}
      </p>

      <section class="flex flex-col gap-3">
        <p
          v-if="!isLoading && reasons.length === 0"
          class="text-sm text-slate-400 dark:text-slate-500"
        >
          {{ t('KANBAN.LOST_REASONS_EMPTY') }}
        </p>
        <ul v-else class="flex flex-col gap-2">
          <li
            v-for="reason in reasons"
            :key="reason.id"
            class="flex items-center justify-between gap-2 rounded-lg bg-slate-50 px-3 py-2 text-sm dark:bg-slate-800"
          >
            <p class="min-w-0 truncate font-medium text-slate-800 dark:text-slate-100">
              {{ reason.name }}
              <span
                v-if="!reason.active"
                class="ml-1 rounded-full bg-slate-200 px-2 py-0.5 text-xs text-slate-500 dark:bg-slate-700 dark:text-slate-400"
              >
                {{ t('KANBAN.INACTIVE') }}
              </span>
            </p>
            <div class="flex shrink-0 flex-wrap justify-end gap-2">
              <button
                type="button"
                class="min-h-9 text-xs font-medium text-slate-600 hover:underline dark:text-slate-300"
                @click="startEdit(reason)"
              >
                {{ t('KANBAN.EDIT') }}
              </button>
              <button
                type="button"
                class="min-h-9 text-xs font-medium text-slate-600 hover:underline dark:text-slate-300"
                @click="toggleActive(reason)"
              >
                {{
                  reason.active
                    ? t('KANBAN.LOST_REASON_DEACTIVATE')
                    : t('KANBAN.LOST_REASON_ACTIVATE')
                }}
              </button>
              <button
                type="button"
                class="min-h-9 text-xs font-medium text-red-600 hover:underline"
                @click="askDelete(reason)"
              >
                {{ t('KANBAN.DELETE') }}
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
            editingId
              ? t('KANBAN.LOST_REASON_EDIT')
              : t('KANBAN.LOST_REASON_NEW')
          }}
        </h3>
        <Input
          v-model="form.name"
          :label="t('KANBAN.LOST_REASON_NAME')"
          :placeholder="t('KANBAN.LOST_REASON_NAME_PLACEHOLDER')"
          @keyup.enter="saveReason"
        />
        <div class="flex items-center justify-between gap-2">
          <label class="text-sm font-medium text-slate-700 dark:text-slate-200">
            {{ t('KANBAN.LOST_REASON_ACTIVE') }}
          </label>
          <Switch v-model="form.active" />
        </div>
        <div class="flex gap-2">
          <button
            type="button"
            :disabled="isSaving"
            class="min-h-9 rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
            @click="saveReason"
          >
            {{ t('KANBAN.SAVE') }}
          </button>
          <button
            v-if="editingId"
            type="button"
            class="min-h-9 rounded-lg border border-slate-300 px-3 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-600 dark:text-slate-200 dark:hover:bg-slate-700"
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
      :title="t('KANBAN.LOST_REASON_DELETE_CONFIRM')"
      :description="reasonToDelete?.name || ''"
      :confirm-button-label="t('KANBAN.DELETE')"
      @confirm="onConfirmDelete"
    />
  </Dialog>
</template>
