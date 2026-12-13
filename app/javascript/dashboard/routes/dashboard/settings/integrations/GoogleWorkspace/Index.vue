<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import GoogleWorkspaceAPI from 'dashboard/api/googleWorkspace';
import { useAlert } from 'dashboard/composables';
import SettingsLayout from '../../SettingsLayout.vue';
import BaseSettingsHeader from '../../components/BaseSettingsHeader.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

const { t, locale } = useI18n();

const isLoading = ref(false);
const configured = ref(true);
const encryptionConfigured = ref(true);
const connection = ref(null);
const upcomingEvents = ref([]);

const formatDate = value =>
  value
    ? new Date(value).toLocaleString(locale.value === 'pt_BR' ? 'pt-BR' : 'en-US')
    : '';

const lastSyncLabel = computed(() =>
  connection.value?.last_synced_at
    ? t('GOOGLE_WORKSPACE.LAST_SYNC', {
        date: formatDate(connection.value.last_synced_at),
      })
    : t('GOOGLE_WORKSPACE.NEVER_SYNCED')
);

const load = async () => {
  isLoading.value = true;
  try {
    const { data } = await GoogleWorkspaceAPI.get();
    configured.value = data.configured;
    encryptionConfigured.value = data.encryption_configured;
    connection.value = data.connection;
    upcomingEvents.value = data.upcoming_events || [];
  } catch (error) {
    useAlert(t('GOOGLE_WORKSPACE.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const connect = async () => {
  try {
    const { data } = await GoogleWorkspaceAPI.authorize();
    window.location.href = data.url;
  } catch (error) {
    useAlert(t('GOOGLE_WORKSPACE.ERROR'));
  }
};

const saveToggle = async (key, value) => {
  connection.value = { ...connection.value, [key]: value };
  try {
    await GoogleWorkspaceAPI.update({ [key]: value });
    useAlert(t('GOOGLE_WORKSPACE.SAVED'));
  } catch (error) {
    useAlert(t('GOOGLE_WORKSPACE.ERROR'));
    load();
  }
};

const syncNow = async () => {
  try {
    await GoogleWorkspaceAPI.syncNow();
    useAlert(t('GOOGLE_WORKSPACE.SYNC_STARTED'));
  } catch (error) {
    useAlert(t('GOOGLE_WORKSPACE.ERROR'));
  }
};

const disconnect = async () => {
  try {
    await GoogleWorkspaceAPI.disconnect();
    connection.value = null;
    upcomingEvents.value = [];
  } catch (error) {
    useAlert(t('GOOGLE_WORKSPACE.ERROR'));
  }
};

onMounted(load);
</script>

<template>
  <SettingsLayout :is-loading="isLoading">
    <template #header>
      <BaseSettingsHeader
        :title="t('GOOGLE_WORKSPACE.TITLE')"
        :description="t('GOOGLE_WORKSPACE.DESCRIPTION')"
      />
    </template>
    <template #body>
      <div class="flex flex-col gap-4">
        <p
          v-if="!configured"
          class="rounded-lg bg-n-amber-5 p-3 text-sm text-n-amber-11"
        >
          {{ t('GOOGLE_WORKSPACE.NOT_CONFIGURED') }}
        </p>
        <p
          v-else-if="!encryptionConfigured"
          class="rounded-lg bg-n-amber-5 p-3 text-sm text-n-amber-11"
        >
          {{ t('GOOGLE_WORKSPACE.ENCRYPTION_REQUIRED') }}
        </p>

        <div v-if="!connection" class="flex">
          <button
            class="rounded-lg bg-n-brand px-4 py-2 text-sm font-medium text-white disabled:opacity-50"
            :disabled="!configured || !encryptionConfigured"
            @click="connect"
          >
            {{ t('GOOGLE_WORKSPACE.CONNECT') }}
          </button>
        </div>

        <template v-else>
          <div
            class="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-n-weak p-4"
          >
            <div class="flex flex-col gap-1">
              <span class="text-sm font-medium text-n-slate-12">
                {{
                  t('GOOGLE_WORKSPACE.CONNECTED_AS', {
                    email: connection.google_email,
                  })
                }}
              </span>
              <span class="text-xs text-n-slate-11">{{ lastSyncLabel }}</span>
              <span
                v-if="connection.last_error"
                class="text-xs text-n-ruby-11"
              >
                {{
                  t('GOOGLE_WORKSPACE.LAST_ERROR', {
                    error: connection.last_error,
                  })
                }}
              </span>
            </div>
            <div class="flex flex-wrap gap-2">
              <button
                class="rounded-lg bg-n-brand px-3 py-2 text-sm font-medium text-white"
                @click="syncNow"
              >
                {{ t('GOOGLE_WORKSPACE.SYNC_NOW') }}
              </button>
              <button
                class="rounded-lg border border-n-weak px-3 py-2 text-sm text-n-slate-12"
                @click="disconnect"
              >
                {{ t('GOOGLE_WORKSPACE.DISCONNECT') }}
              </button>
            </div>
          </div>

          <label class="flex items-center justify-between gap-3">
            <span class="text-sm text-n-slate-12">
              {{ t('GOOGLE_WORKSPACE.SYNC_CALENDAR') }}
            </span>
            <Switch
              :model-value="connection.sync_calendar"
              @update:model-value="saveToggle('sync_calendar', $event)"
            />
          </label>
          <label class="flex items-center justify-between gap-3">
            <span class="text-sm text-n-slate-12">
              {{ t('GOOGLE_WORKSPACE.SYNC_CONTACTS') }}
            </span>
            <Switch
              :model-value="connection.sync_contacts"
              @update:model-value="saveToggle('sync_contacts', $event)"
            />
          </label>

          <h3 class="text-sm font-semibold text-n-slate-12">
            {{ t('GOOGLE_WORKSPACE.UPCOMING') }}
          </h3>
          <p v-if="!upcomingEvents.length" class="text-sm text-n-slate-11">
            {{ t('GOOGLE_WORKSPACE.NO_EVENTS') }}
          </p>
          <ul v-else class="flex flex-col divide-y divide-n-weak">
            <li
              v-for="event in upcomingEvents"
              :key="event.id"
              class="flex flex-wrap items-center justify-between gap-2 py-2"
            >
              <span class="text-sm text-n-slate-12">{{ event.title }}</span>
              <span class="text-xs text-n-slate-11">
                {{
                  event.all_day
                    ? t('GOOGLE_WORKSPACE.ALL_DAY')
                    : formatDate(event.starts_at)
                }}
              </span>
            </li>
          </ul>
        </template>
      </div>
    </template>
  </SettingsLayout>
</template>
