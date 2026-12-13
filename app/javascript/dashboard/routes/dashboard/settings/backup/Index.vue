<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import AccountBackupAPI from 'dashboard/api/accountBackup';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';

const { t } = useI18n();
const router = useRouter();
const { accountId } = useAccount();
const inboxes = useMapGetter('inboxes/getInboxes');
const agents = useMapGetter('agents/getAgents');

const status = ref(null);
const isLoading = ref(true);
const isSaving = ref(false);
const generatingBackup = ref(false);
const exportingConversations = ref(false);
const filters = ref({ since: '', until: '', inbox_id: '', assignee_id: '', status: '' });

const restoreFile = ref(null);
const restorePreview = ref(null);
const restoreConfirmed = ref(false);
const restoreResult = ref(null);
const isRestoring = ref(false);

let pollTimer = null;

const inputClass =
  'w-full rounded-lg border border-slate-300 bg-white px-2 py-2 text-sm dark:border-slate-600 dark:bg-slate-800 dark:text-slate-100';
const labelClass = 'text-xs font-medium text-slate-500 dark:text-slate-400';
const primaryButtonClass =
  'rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50';
const secondaryButtonClass =
  'rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700';

const previewCounts = computed(() =>
  Object.entries(restorePreview.value?.counts || {}).filter(([, count]) => count > 0)
);
const resultRows = computed(() =>
  Object.entries(restoreResult.value || {}).filter(
    ([, counts]) => counts.created || counts.skipped || counts.failed
  )
);

const formatDate = value =>
  value ? new Date(value).toLocaleString() : t('ACCOUNT_BACKUP.NEVER');
const formatSize = bytes => {
  if (!bytes) return '';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
};

const fetchStatus = async () => {
  const response = await AccountBackupAPI.get();
  status.value = response.data;
};

// Depois de pedir a geração, confere de tempos em tempos até o arquivo
// novo aparecer (ou desistir e deixar o botão de baixar o anterior).
const pollUntil = (key, previousCreatedAt, done) => {
  let attempts = 0;
  const tick = async () => {
    attempts += 1;
    try {
      await fetchStatus();
    } catch {
      // mantém tentando; o erro aparece na próxima ação da usuária
    }
    const current = status.value?.[key]?.created_at;
    if (current && current !== previousCreatedAt) {
      done(true);
      return;
    }
    if (attempts >= 40) {
      done(false);
      return;
    }
    pollTimer = setTimeout(tick, 3000);
  };
  pollTimer = setTimeout(tick, 3000);
};

const saveConfig = async () => {
  isSaving.value = true;
  try {
    const response = await AccountBackupAPI.updateConfig({
      enabled: status.value.enabled,
      frequency: status.value.frequency,
    });
    status.value = response.data;
    useAlert(t('ACCOUNT_BACKUP.SAVED'));
  } catch {
    useAlert(t('ACCOUNT_BACKUP.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const generateBackup = async () => {
  generatingBackup.value = true;
  const previous = status.value?.last_backup?.created_at;
  try {
    await AccountBackupAPI.generate();
    pollUntil('last_backup', previous, ready => {
      generatingBackup.value = false;
      useAlert(ready ? t('ACCOUNT_BACKUP.GENERATED') : t('ACCOUNT_BACKUP.STILL_GENERATING'));
    });
  } catch {
    generatingBackup.value = false;
    useAlert(t('ACCOUNT_BACKUP.ERROR'));
  }
};

const exportConversations = async () => {
  exportingConversations.value = true;
  const previous = status.value?.conversations_export?.created_at;
  const payload = Object.fromEntries(
    Object.entries(filters.value).filter(([, value]) => value !== '')
  );
  if (payload.until) payload.until = `${payload.until}T23:59:59`;
  try {
    await AccountBackupAPI.exportConversations(payload);
    pollUntil('conversations_export', previous, ready => {
      exportingConversations.value = false;
      useAlert(ready ? t('ACCOUNT_BACKUP.EXPORT_READY') : t('ACCOUNT_BACKUP.STILL_GENERATING'));
    });
  } catch {
    exportingConversations.value = false;
    useAlert(t('ACCOUNT_BACKUP.ERROR'));
  }
};

const onRestoreFile = async event => {
  restoreFile.value = event.target.files?.[0] || null;
  restorePreview.value = null;
  restoreResult.value = null;
  restoreConfirmed.value = false;
  if (!restoreFile.value) return;
  const formData = new FormData();
  formData.append('file', restoreFile.value);
  try {
    const response = await AccountBackupAPI.previewRestore(formData);
    restorePreview.value = response.data;
  } catch {
    useAlert(t('ACCOUNT_BACKUP.INVALID_FILE'));
    restoreFile.value = null;
  }
};

const runRestore = async () => {
  if (!restoreFile.value || !restoreConfirmed.value) return;
  isRestoring.value = true;
  const formData = new FormData();
  formData.append('file', restoreFile.value);
  formData.append('confirm', 'true');
  try {
    const response = await AccountBackupAPI.restore(formData);
    restoreResult.value = response.data.result;
    useAlert(t('ACCOUNT_BACKUP.RESTORED'));
  } catch {
    useAlert(t('ACCOUNT_BACKUP.ERROR'));
  } finally {
    isRestoring.value = false;
  }
};

const goTo = name => router.push({ name, params: { accountId: accountId.value } });

onMounted(async () => {
  try {
    await fetchStatus();
  } catch {
    useAlert(t('ACCOUNT_BACKUP.ERROR'));
  } finally {
    isLoading.value = false;
  }
});

onBeforeUnmount(() => {
  if (pollTimer) clearTimeout(pollTimer);
});
</script>

<template>
  <SettingsLayout :is-loading="isLoading" :loading-message="t('ACCOUNT_BACKUP.LOADING')">
    <template #header>
      <BaseSettingsHeader
        :title="t('ACCOUNT_BACKUP.TITLE')"
        :description="t('ACCOUNT_BACKUP.DESCRIPTION')"
      />
    </template>

    <div v-if="status" class="flex flex-col gap-6 p-4 sm:p-6">
      <!-- Planilha de conversas -->
      <section class="flex flex-col gap-3 rounded-xl border border-slate-200 p-4 dark:border-slate-700">
        <h3 class="text-base font-semibold text-slate-900 dark:text-white">
          {{ t('ACCOUNT_BACKUP.CONVERSATIONS_TITLE') }}
        </h3>
        <p class="text-sm text-slate-500 dark:text-slate-400">
          {{ t('ACCOUNT_BACKUP.CONVERSATIONS_DESCRIPTION') }}
        </p>
        <div class="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-5">
          <label class="flex flex-col gap-1">
            <span :class="labelClass">{{ t('ACCOUNT_BACKUP.FILTER_SINCE') }}</span>
            <input v-model="filters.since" type="date" :class="inputClass" />
          </label>
          <label class="flex flex-col gap-1">
            <span :class="labelClass">{{ t('ACCOUNT_BACKUP.FILTER_UNTIL') }}</span>
            <input v-model="filters.until" type="date" :class="inputClass" />
          </label>
          <label class="flex flex-col gap-1">
            <span :class="labelClass">{{ t('ACCOUNT_BACKUP.FILTER_INBOX') }}</span>
            <select v-model="filters.inbox_id" :class="inputClass">
              <option value="">{{ t('ACCOUNT_BACKUP.FILTER_ALL') }}</option>
              <option v-for="inbox in inboxes" :key="inbox.id" :value="inbox.id">
                {{ inbox.name }}
              </option>
            </select>
          </label>
          <label class="flex flex-col gap-1">
            <span :class="labelClass">{{ t('ACCOUNT_BACKUP.FILTER_AGENT') }}</span>
            <select v-model="filters.assignee_id" :class="inputClass">
              <option value="">{{ t('ACCOUNT_BACKUP.FILTER_ALL') }}</option>
              <option v-for="agent in agents" :key="agent.id" :value="agent.id">
                {{ agent.name }}
              </option>
            </select>
          </label>
          <label class="flex flex-col gap-1">
            <span :class="labelClass">{{ t('ACCOUNT_BACKUP.FILTER_STATUS') }}</span>
            <select v-model="filters.status" :class="inputClass">
              <option value="">{{ t('ACCOUNT_BACKUP.FILTER_ALL') }}</option>
              <option value="open">{{ t('ACCOUNT_BACKUP.STATUS_OPEN') }}</option>
              <option value="pending">{{ t('ACCOUNT_BACKUP.STATUS_PENDING') }}</option>
              <option value="resolved">{{ t('ACCOUNT_BACKUP.STATUS_RESOLVED') }}</option>
              <option value="snoozed">{{ t('ACCOUNT_BACKUP.STATUS_SNOOZED') }}</option>
            </select>
          </label>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <button type="button" :class="primaryButtonClass" :disabled="exportingConversations" @click="exportConversations">
            {{ exportingConversations ? t('ACCOUNT_BACKUP.GENERATING') : t('ACCOUNT_BACKUP.EXPORT_CONVERSATIONS') }}
          </button>
          <a
            v-if="status.conversations_export"
            :href="status.conversations_export.download_url"
            :class="secondaryButtonClass"
          >
            {{ t('ACCOUNT_BACKUP.DOWNLOAD_EXPORT') }}
            ({{ formatDate(status.conversations_export.created_at) }})
          </a>
        </div>
        <p class="text-sm text-slate-500 dark:text-slate-400">
          {{ t('ACCOUNT_BACKUP.OTHER_EXPORTS') }}
        </p>
        <div class="flex flex-wrap gap-2">
          <button type="button" :class="secondaryButtonClass" @click="goTo('kanban_dashboard')">
            {{ t('ACCOUNT_BACKUP.GO_DEALS') }}
          </button>
          <button type="button" :class="secondaryButtonClass" @click="goTo('contacts_dashboard_index')">
            {{ t('ACCOUNT_BACKUP.GO_CONTACTS') }}
          </button>
        </div>
      </section>

      <!-- Backup da conta -->
      <section class="flex flex-col gap-3 rounded-xl border border-slate-200 p-4 dark:border-slate-700">
        <h3 class="text-base font-semibold text-slate-900 dark:text-white">
          {{ t('ACCOUNT_BACKUP.BACKUP_TITLE') }}
        </h3>
        <p class="text-sm text-slate-500 dark:text-slate-400">
          {{ t('ACCOUNT_BACKUP.BACKUP_DESCRIPTION') }}
        </p>
        <div class="flex flex-wrap items-end gap-3">
          <label class="flex items-center gap-2 text-sm text-slate-700 dark:text-slate-200">
            <input v-model="status.enabled" type="checkbox" class="size-4" />
            {{ t('ACCOUNT_BACKUP.ENABLED') }}
          </label>
          <label class="flex flex-col gap-1">
            <span :class="labelClass">{{ t('ACCOUNT_BACKUP.FREQUENCY') }}</span>
            <select v-model="status.frequency" :class="inputClass">
              <option value="daily">{{ t('ACCOUNT_BACKUP.FREQUENCY_DAILY') }}</option>
              <option value="weekly">{{ t('ACCOUNT_BACKUP.FREQUENCY_WEEKLY') }}</option>
            </select>
          </label>
          <button type="button" :class="secondaryButtonClass" :disabled="isSaving" @click="saveConfig">
            {{ t('ACCOUNT_BACKUP.SAVE') }}
          </button>
        </div>
        <p class="text-sm text-slate-500 dark:text-slate-400">
          {{ t('ACCOUNT_BACKUP.LAST_GENERATED', { date: formatDate(status.last_generated_at) }) }}
        </p>
        <p v-if="status.last_error" class="text-sm text-red-600 dark:text-red-400">
          {{ t('ACCOUNT_BACKUP.LAST_ERROR', { error: status.last_error }) }}
        </p>
        <div class="flex flex-wrap items-center gap-2">
          <button type="button" :class="primaryButtonClass" :disabled="generatingBackup" @click="generateBackup">
            {{ generatingBackup ? t('ACCOUNT_BACKUP.GENERATING') : t('ACCOUNT_BACKUP.GENERATE_NOW') }}
          </button>
          <a v-if="status.last_backup" :href="status.last_backup.download_url" :class="secondaryButtonClass">
            {{ t('ACCOUNT_BACKUP.DOWNLOAD_LAST') }}
            ({{ formatDate(status.last_backup.created_at) }} · {{ formatSize(status.last_backup.byte_size) }})
          </a>
        </div>
      </section>

      <!-- Restaurar -->
      <section class="flex flex-col gap-3 rounded-xl border border-slate-200 p-4 dark:border-slate-700">
        <h3 class="text-base font-semibold text-slate-900 dark:text-white">
          {{ t('ACCOUNT_BACKUP.RESTORE_TITLE') }}
        </h3>
        <p class="text-sm text-slate-500 dark:text-slate-400">
          {{ t('ACCOUNT_BACKUP.RESTORE_DESCRIPTION') }}
        </p>
        <input type="file" accept=".json,application/json" :class="inputClass" @change="onRestoreFile" />
        <div v-if="restorePreview" class="flex flex-col gap-2 text-sm text-slate-700 dark:text-slate-200">
          <p>
            {{ t('ACCOUNT_BACKUP.PREVIEW_FROM', {
              account: restorePreview.account_name || '-',
              date: formatDate(restorePreview.generated_at),
            }) }}
          </p>
          <ul class="grid grid-cols-1 gap-1 sm:grid-cols-2 lg:grid-cols-3">
            <li v-for="[key, count] in previewCounts" :key="key">
              {{ t(`ACCOUNT_BACKUP.COUNTS.${key.toUpperCase()}`) }}: {{ count }}
            </li>
          </ul>
          <label class="flex items-start gap-2">
            <input v-model="restoreConfirmed" type="checkbox" class="mt-0.5 size-4" />
            <span>{{ t('ACCOUNT_BACKUP.RESTORE_CONFIRM') }}</span>
          </label>
          <div>
            <button
              type="button"
              :class="primaryButtonClass"
              :disabled="!restoreConfirmed || isRestoring"
              @click="runRestore"
            >
              {{ isRestoring ? t('ACCOUNT_BACKUP.RESTORING') : t('ACCOUNT_BACKUP.RESTORE_RUN') }}
            </button>
          </div>
        </div>
        <div v-if="resultRows.length" class="flex flex-col gap-1 text-sm text-slate-700 dark:text-slate-200">
          <p class="font-semibold">{{ t('ACCOUNT_BACKUP.RESULT_TITLE') }}</p>
          <p v-for="[key, counts] in resultRows" :key="key">
            {{ t(`ACCOUNT_BACKUP.COUNTS.${key.toUpperCase()}`) }} —
            {{ t('ACCOUNT_BACKUP.RESULT_LINE', counts) }}
          </p>
        </div>
      </section>
    </div>
  </SettingsLayout>
</template>
