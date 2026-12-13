<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import DealsAPI from 'dashboard/api/deals';

const props = defineProps({
  pipelines: {
    type: Array,
    default: () => [],
  },
  pipelineId: {
    type: [Number, String],
    default: null,
  },
});

const emit = defineEmits(['close', 'imported']);

const { t } = useI18n();
const store = useStore();
const dialogRef = ref(null);

const selectedPipelineId = ref(props.pipelineId || props.pipelines[0]?.id || null);
const stages = computed(() =>
  selectedPipelineId.value
    ? store.getters['kanban/getStages'](selectedPipelineId.value)
    : []
);
const selectedStageId = ref(stages.value[0]?.id || null);
const file = ref(null);
const fileInputRef = ref(null);
const isImporting = ref(false);
const result = ref(null);

const onPipelineChange = () => {
  selectedStageId.value = stages.value[0]?.id || null;
};

const downloadBlob = (blob, filename) => {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = filename;
  link.click();
  URL.revokeObjectURL(url);
};

const downloadTemplate = async () => {
  if (!selectedPipelineId.value) return;
  try {
    const response = await DealsAPI.importTemplate(selectedPipelineId.value);
    downloadBlob(response.data, 'modelo-importacao-negocios.csv');
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  }
};

const onFileChange = event => {
  file.value = event.target.files?.[0] || null;
};

// Depois do resultado, o botão do modal vira "Fechar": o modal continua
// aberto mostrando quantos entraram e quais linhas falharam.
const onConfirm = () => {
  if (result.value) {
    emit('close');
    return;
  }
  doImport();
};

const doImport = async () => {
  if (!file.value) {
    useAlert(t('KANBAN.IMPORT_NO_FILE'));
    return;
  }
  if (!selectedPipelineId.value || !selectedStageId.value) {
    useAlert(t('KANBAN.API.ERROR'));
    return;
  }
  isImporting.value = true;
  try {
    const formData = new FormData();
    formData.append('file', file.value);
    formData.append('pipeline_id', selectedPipelineId.value);
    formData.append('stage_id', selectedStageId.value);
    const response = await DealsAPI.importCsv(formData);
    result.value = response.data;
    if (response.data.imported > 0) emit('imported', selectedPipelineId.value);
  } catch (error) {
    useAlert(error?.response?.data?.message || t('KANBAN.API.ERROR'));
  } finally {
    isImporting.value = false;
  }
};
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="edit"
    width="2xl"
    :title="t('KANBAN.IMPORT_TITLE')"
    :confirm-button-label="
      result ? t('KANBAN.CLOSE') : t('KANBAN.IMPORT_CSV')
    "
    :is-loading="isImporting"
    @confirm="onConfirm"
    @close="$emit('close')"
  >
    <div class="flex flex-col gap-4">
      <div class="grid grid-cols-2 gap-4">
        <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
          {{ t('KANBAN.IMPORT_PIPELINE') }}
          <select
            v-model="selectedPipelineId"
            class="rounded-lg border border-slate-300 px-2 py-2 text-sm bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
            @change="onPipelineChange"
          >
            <option
              v-for="pipeline in pipelines"
              :key="pipeline.id"
              :value="pipeline.id"
            >
              {{ pipeline.name }}
            </option>
          </select>
        </label>
        <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
          {{ t('KANBAN.STAGE') }}
          <select
            v-model="selectedStageId"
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
      </div>
      <div>
        <button
          type="button"
          class="text-sm font-medium text-woot-500 hover:underline"
          @click="downloadTemplate"
        >
          {{ t('KANBAN.IMPORT_TEMPLATE') }}
        </button>
      </div>
      <label class="flex flex-col gap-1 text-sm font-medium text-slate-700 dark:text-slate-200">
        {{ t('KANBAN.IMPORT_FILE') }}
        <input
          ref="fileInputRef"
          type="file"
          accept=".csv,text/csv"
          class="rounded-lg border border-slate-300 px-2 py-2 text-sm font-normal bg-white dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100"
          @change="onFileChange"
        />
      </label>
      <div v-if="result" class="flex flex-col gap-3 border-t border-slate-200 pt-4 dark:border-slate-700">
        <p class="text-sm font-semibold text-slate-800 dark:text-slate-100">
          {{ t('KANBAN.IMPORT_RESULT') }} —
          {{ t('KANBAN.IMPORT_IMPORTED', { count: result.imported }) }}
        </p>
        <div v-if="result.failed?.length > 0">
          <p class="text-sm font-medium text-red-700 dark:text-red-400">
            {{ t('KANBAN.IMPORT_FAILED_ROWS') }}
          </p>
          <ul class="mt-1 flex max-h-48 flex-col gap-1 overflow-y-auto">
            <li
              v-for="failure in result.failed"
              :key="failure.row"
              class="text-sm text-slate-600 dark:text-slate-300"
            >
              {{ t('KANBAN.IMPORT_ROW', { row: failure.row }) }}:
              {{ failure.error }}
            </li>
          </ul>
        </div>
      </div>
    </div>
  </Dialog>
</template>
