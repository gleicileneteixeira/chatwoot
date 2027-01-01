<script setup>
import { computed, onMounted, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import AiHubAPI from 'dashboard/api/aiHub';
import { useAlert } from 'dashboard/composables';
import SettingsLayout from '../../SettingsLayout.vue';
import BaseSettingsHeader from '../../components/BaseSettingsHeader.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
// RescueSection saiu da tela do Hub (caixa de entrada não é no Hub);
// a função e as configs guardadas seguem no backend e voltam no Capitão.

const { t } = useI18n();

const credentials = ref([]);
const encryptionConfigured = ref(true);
const isLoading = ref(false);
const isSaving = ref(false);
const showForm = ref(false);
const editingId = ref(null);
const form = ref({
  provider: 'openrouter',
  label: '',
  api_key: '',
  base_url: 'https://openrouter.ai/api/v1',
  free_provider: false,
  default_context_window: '',
});
const expandedId = ref(null);
const modelsByCredential = ref({});
const modelsLoadingId = ref(null);
const testingId = ref(null);
const discoveringId = ref(null);
const credentialToDelete = ref(null);
const confirmDialogRef = ref(null);

const PROVIDERS = [
  { value: 'groq', baseUrl: 'https://api.groq.com/openai/v1', tokenUrl: 'https://console.groq.com/keys', free: true },
  { value: 'openrouter', baseUrl: 'https://openrouter.ai/api/v1', tokenUrl: 'https://openrouter.ai/keys', free: false },
  { value: 'gemini', baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai', tokenUrl: 'https://aistudio.google.com/apikey', free: true },
  { value: 'cerebras', baseUrl: 'https://api.cerebras.ai/v1', tokenUrl: 'https://cloud.cerebras.ai', free: false },
  { value: 'mistral', baseUrl: 'https://api.mistral.ai/v1', tokenUrl: 'https://console.mistral.ai/api-keys', free: false },
  { value: 'ollama', baseUrl: 'http://localhost:11434/v1', tokenUrl: 'https://ollama.com/download', free: true },
  { value: 'elevenlabs', baseUrl: 'https://api.elevenlabs.io/v1', tokenUrl: 'https://elevenlabs.io/app/settings/api-keys', free: false },
  { value: 'openai_compatible', baseUrl: '', tokenUrl: 'https://platform.openai.com/api-keys', free: false },
];
const PROVIDER_DEFAULTS = Object.fromEntries(PROVIDERS.map(p => [p.value, p.baseUrl]));
const providerInfo = value => PROVIDERS.find(p => p.value === value) || PROVIDERS[0];
const freeOnly = ref(true);

const providerLabel = provider =>
  t(`AI_HUB.PROVIDER_${provider.toUpperCase()}`);

const hubActive = computed(() =>
  credentials.value.some(
    credential =>
      credential.enabled &&
      credential.status === 'ok' &&
      credential.provider !== 'elevenlabs' &&
      (freeOnly.value
        ? credential.free_models_count > 0
        : credential.models_count > 0)
  )
);

const statusClass = credential => {
  if (!credential.enabled) return 'bg-n-slate-6 text-n-slate-11';
  if (credential.status === 'ok') return 'bg-n-teal-5 text-n-teal-11';
  if (credential.status === 'invalid') return 'bg-n-ruby-5 text-n-ruby-11';
  return 'bg-n-amber-5 text-n-amber-11';
};

const statusLabel = credential => {
  if (!credential.enabled) return t('AI_HUB.STATUS_DISABLED');
  if (credential.status === 'ok') return t('AI_HUB.STATUS_OK');
  if (credential.status === 'invalid') return t('AI_HUB.STATUS_INVALID');
  return t('AI_HUB.STATUS_ERROR');
};

const formatContextWindow = value => {
  if (!value) return t('AI_HUB.UNKNOWN');
  if (value >= 1000) return `${Math.round(value / 1000)}k`;
  return `${value}`;
};

// Aplica a credencial devolvida pela ação na lista local, sem recarregar
// tudo (recarregar ligava o loading da tela inteira e piscava).
const upsertCredential = credential => {
  const { discovery, ...rest } = credential;
  const index = credentials.value.findIndex(c => c.id === rest.id);
  if (index === -1) {
    credentials.value = [...credentials.value, rest];
  } else {
    credentials.value = credentials.value.map((c, i) =>
      i === index ? { ...c, ...rest } : c
    );
  }
};

const patchCredential = (id, changes) => {
  credentials.value = credentials.value.map(c =>
    c.id === id ? { ...c, ...changes } : c
  );
};

const loadCredentials = async () => {
  isLoading.value = true;
  try {
    const { data } = await AiHubAPI.get();
    credentials.value = data.credentials || [];
    encryptionConfigured.value = data.encryption_configured !== false;
    freeOnly.value = data.free_only !== false;
  } catch {
    useAlert(t('AI_HUB.TEST_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const onProviderChange = () => {
  const info = providerInfo(form.value.provider);
  form.value.base_url = info.baseUrl;
  form.value.free_provider = info.free;
};

const toggleFreeOnly = async () => {
  try {
    await AiHubAPI.updateSettings(freeOnly.value);
    useAlert(freeOnly.value ? t('AI_HUB.FREE_ONLY_ON') : t('AI_HUB.FREE_ONLY_OFF'));
  } catch {
    freeOnly.value = !freeOnly.value;
    useAlert(t('AI_HUB.TEST_ERROR'));
  }
};

const openNewForm = provider => {
  editingId.value = null;
  const info = providerInfo(provider || 'openrouter');
  form.value = {
    provider: info.value,
    label: '',
    api_key: '',
    base_url: info.baseUrl,
    free_provider: info.free,
    default_context_window: '',
  };
  showForm.value = true;
};

const openEditForm = credential => {
  editingId.value = credential.id;
  form.value = {
    provider: credential.provider,
    label: credential.label,
    api_key: '',
    base_url: credential.base_url || '',
    free_provider: !!credential.free_provider,
    default_context_window: credential.default_context_window || '',
  };
  showForm.value = true;
};

const saveCredential = async () => {
  isSaving.value = true;
  try {
    const payload = {
      provider: form.value.provider,
      label: form.value.label,
      base_url: form.value.base_url,
      free_provider: form.value.free_provider,
      default_context_window: form.value.default_context_window || null,
    };
    if (form.value.api_key) payload.api_key = form.value.api_key;
    const { data } = editingId.value
      ? await AiHubAPI.update(editingId.value, payload)
      : await AiHubAPI.create(payload);
    useAlert(t('AI_HUB.SAVED'));
    if (data.discovery) {
      useAlert(
        t('AI_HUB.DISCOVERED', {
          discovered: data.discovery.discovered,
          free: data.discovery.free,
        })
      );
    }
    showForm.value = false;
    upsertCredential(data);
  } catch (error) {
    // Mostra a causa de verdade: antes qualquer erro que não fosse 422
    // virava "Erro de conexão" e ninguém sabia o que tinha acontecido.
    const code = error?.response?.data?.code;
    const serverMessage = error?.response?.data?.message;
    if (code === 'invalid_key') {
      useAlert(t('AI_HUB.KEY_INVALID'));
    } else if (code === 'encryption_required') {
      useAlert(t('AI_HUB.ENCRYPTION_WARNING'));
    } else if (code === 'encryption_misconfigured') {
      useAlert(t('AI_HUB.ENCRYPTION_MISCONFIGURED'));
    } else if (serverMessage) {
      useAlert(t('AI_HUB.SAVE_ERROR', { message: serverMessage }));
    } else {
      useAlert(t('AI_HUB.TEST_ERROR'));
    }
  } finally {
    isSaving.value = false;
  }
};

const toggleCredential = async credential => {
  try {
    await AiHubAPI.update(credential.id, { enabled: credential.enabled });
  } catch {
    credential.enabled = !credential.enabled;
    useAlert(t('AI_HUB.TEST_ERROR'));
  }
};

const testConnection = async credential => {
  testingId.value = credential.id;
  try {
    const { data } = await AiHubAPI.testConnection(credential.id);
    if (data.status === 'ok') {
      useAlert(t('AI_HUB.TEST_OK'));
    } else if (data.status === 'invalid') {
      useAlert(t('AI_HUB.TEST_INVALID'));
    } else {
      useAlert(data.error || t('AI_HUB.TEST_ERROR'));
    }
    patchCredential(credential.id, {
      status: data.status,
      last_error: data.error || null,
      ...(data.status === 'ok' ? { last_error: null } : {}),
    });
  } catch {
    useAlert(t('AI_HUB.TEST_ERROR'));
  } finally {
    testingId.value = null;
  }
};

const discoverModels = async credential => {
  discoveringId.value = credential.id;
  try {
    const { data } = await AiHubAPI.discoverModels(credential.id);
    useAlert(
      t('AI_HUB.DISCOVERED', { discovered: data.discovered, free: data.free })
    );
    patchCredential(credential.id, {
      status: data.status,
      models_count: data.discovered,
      free_models_count: data.free,
      ...(data.status === 'ok' ? { last_error: null } : {}),
    });
    if (expandedId.value === credential.id) {
      await loadModels(credential);
    }
  } catch {
    useAlert(t('AI_HUB.TEST_ERROR'));
  } finally {
    discoveringId.value = null;
  }
};

const loadModels = async credential => {
  modelsLoadingId.value = credential.id;
  try {
    const { data } = await AiHubAPI.getModels(credential.id);
    modelsByCredential.value = {
      ...modelsByCredential.value,
      [credential.id]: data.models || [],
    };
  } catch {
    useAlert(t('AI_HUB.TEST_ERROR'));
  } finally {
    modelsLoadingId.value = null;
  }
};

const toggleModels = credential => {
  if (expandedId.value === credential.id) {
    expandedId.value = null;
    return;
  }
  expandedId.value = credential.id;
  if (!modelsByCredential.value[credential.id]) {
    loadModels(credential);
  }
};

const toggleModel = async (credential, model) => {
  try {
    await AiHubAPI.updateModel(credential.id, model.id, {
      enabled: model.enabled,
    });
  } catch {
    model.enabled = !model.enabled;
    useAlert(t('AI_HUB.TEST_ERROR'));
  }
};

const confirmDelete = credential => {
  credentialToDelete.value = credential;
  confirmDialogRef.value?.open?.();
};

const deleteCredential = async () => {
  if (!credentialToDelete.value) return;
  try {
    const deletedId = credentialToDelete.value.id;
    await AiHubAPI.delete(deletedId);
    useAlert(t('AI_HUB.DELETED'));
    credentials.value = credentials.value.filter(c => c.id !== deletedId);
  } catch {
    useAlert(t('AI_HUB.TEST_ERROR'));
  } finally {
    confirmDialogRef.value?.close?.();
    credentialToDelete.value = null;
  }
};

const route = useRoute();

onMounted(async () => {
  await loadCredentials();
  const provider =
    route.query.provider ||
    new URLSearchParams(window.location.search).get('provider');
  if (provider) openNewForm(provider);
});
</script>

<template>
  <SettingsLayout
    :is-loading="isLoading"
    :loading-message="$t('AI_HUB.LOADING')"
  >
    <template #header>
      <BaseSettingsHeader
        :title="$t('AI_HUB.TITLE')"
        :description="$t('AI_HUB.DESCRIPTION')"
      />
    </template>
    <template #body>
      <div class="flex flex-col gap-4">
        <div
          v-if="!encryptionConfigured"
          class="p-3 rounded-lg bg-n-amber-5 text-n-amber-11 text-sm"
        >
          {{ $t('AI_HUB.ENCRYPTION_WARNING') }}
        </div>
        <div class="flex items-center gap-2">
          <span
            class="inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-xs font-medium"
            :class="
              hubActive
                ? 'bg-n-teal-5 text-n-teal-11'
                : 'bg-n-slate-6 text-n-slate-11'
            "
          >
            <span
              class="size-2 rounded-full"
              :class="hubActive ? 'bg-n-teal-9' : 'bg-n-slate-8'"
            />
            {{
              hubActive ? $t('AI_HUB.HUB_ACTIVE') : $t('AI_HUB.HUB_INACTIVE')
            }}
          </span>
        </div>
        <label class="flex items-start gap-3 rounded-lg border border-n-weak p-4">
          <Switch v-model="freeOnly" @change="toggleFreeOnly" />
          <span>
            <span class="block text-sm font-medium text-n-slate-12">{{ $t('AI_HUB.FREE_ONLY') }}</span>
            <span class="block text-xs text-n-slate-10">{{ $t('AI_HUB.FREE_ONLY_HELP') }}</span>
          </span>
        </label>
        <div>
          <button
            class="rounded-lg bg-n-brand px-4 py-2 text-sm font-medium text-n-brand-text"
            :disabled="!encryptionConfigured"
            @click="openNewForm()"
          >
            {{ $t('AI_HUB.ADD_CREDENTIAL') }}
          </button>
        </div>

        <div v-if="showForm" class="rounded-lg border border-n-weak p-4">
          <h2 class="text-base font-medium text-n-slate-12 mb-4">
            {{
              editingId
                ? $t('AI_HUB.EDIT_CREDENTIAL')
                : $t('AI_HUB.ADD_CREDENTIAL')
            }}
          </h2>
          <div class="flex flex-col gap-3 max-w-xl">
            <label class="flex flex-col gap-1 text-sm text-n-slate-11">
              {{ $t('AI_HUB.PROVIDER') }}
              <select
                v-model="form.provider"
                class="rounded-lg border border-n-weak bg-n-solid-2 px-3 py-2 text-sm text-n-slate-12"
                @change="onProviderChange"
              >
                <option v-for="p in PROVIDERS" :key="p.value" :value="p.value">
                  {{ providerLabel(p.value) }}
                </option>
              </select>
            </label>
            <a
              :href="providerInfo(form.provider).tokenUrl"
              target="_blank"
              rel="noopener noreferrer"
              class="text-sm font-medium text-n-brand hover:underline"
            >
              {{ providerInfo(form.provider).free ? $t('AI_HUB.GET_FREE_TOKEN') : $t('AI_HUB.GET_TOKEN') }} ↗
            </a>
            <p class="text-xs text-n-slate-10 -mt-1">{{ $t('AI_HUB.MULTI_KEYS_HELP') }}</p>
            <Input
              v-model="form.label"
              :label="$t('AI_HUB.LABEL')"
              :placeholder="$t('AI_HUB.LABEL_PLACEHOLDER')"
            />
            <Input
              v-model="form.api_key"
              type="password"
              :label="$t('AI_HUB.API_KEY')"
              :placeholder="$t('AI_HUB.API_KEY_PLACEHOLDER')"
              :message="editingId ? $t('AI_HUB.API_KEY_KEEP') : ''"
            />
            <Input
              v-model="form.base_url"
              :label="$t('AI_HUB.BASE_URL')"
              placeholder="https://api.exemplo.com/v1"
            />
            <label class="flex items-center gap-2 text-sm text-n-slate-11">
              <Switch v-model="form.free_provider" />
              {{ $t('AI_HUB.FREE_PROVIDER') }}
            </label>
            <p class="text-xs text-n-slate-10 -mt-2">
              {{ $t('AI_HUB.FREE_PROVIDER_HELP') }}
            </p>
            <Input
              v-model="form.default_context_window"
              type="number"
              :label="$t('AI_HUB.DEFAULT_CONTEXT_WINDOW')"
              :message="$t('AI_HUB.DEFAULT_CONTEXT_WINDOW_HELP')"
            />
            <div class="flex gap-2">
              <button
                class="rounded-lg bg-n-brand px-4 py-2 text-sm font-medium text-n-brand-text disabled:opacity-50"
                :disabled="isSaving || (!form.api_key && !editingId && form.provider !== 'ollama')"
                @click="saveCredential"
              >
                {{ $t('AI_HUB.SAVE') }}
              </button>
              <button
                class="rounded-lg border border-n-weak px-4 py-2 text-sm text-n-slate-11"
                @click="showForm = false"
              >
                {{ $t('AI_HUB.CANCEL') }}
              </button>
            </div>
          </div>
        </div>

        <div
          v-if="!credentials.length && !isLoading"
          class="rounded-lg border border-n-weak p-4 text-sm text-n-slate-11"
        >
          {{ $t('AI_HUB.NO_CREDENTIALS') }}
        </div>

        <div
          v-for="credential in credentials"
          :key="credential.id"
          class="rounded-lg border border-n-weak p-4"
        >
          <div class="flex flex-wrap items-center gap-2">
            <span class="min-w-0 break-all font-medium text-n-slate-12">
              {{ credential.label || providerLabel(credential.provider) }}
            </span>
            <span class="text-sm text-n-slate-10">
              {{ providerLabel(credential.provider) }}
            </span>
            <span class="min-w-0 break-all text-sm text-n-slate-10 font-mono">
              {{ credential.masked_key }}
            </span>
            <span
              class="rounded-full px-2 py-0.5 text-xs font-medium"
              :class="statusClass(credential)"
            >
              {{ statusLabel(credential) }}
            </span>
            <span class="text-xs text-n-slate-10">
              {{
                $t('AI_HUB.FREE_MODELS', {
                  count: credential.free_models_count,
                })
              }}
            </span>
            <div class="flex items-center gap-2 ml-auto">
              <span class="text-xs text-n-slate-10">
                {{ $t('AI_HUB.ENABLED') }}
              </span>
              <Switch v-model="credential.enabled" @change="toggleCredential(credential)" />
            </div>
          </div>
          <div v-if="credential.last_error" class="mt-2 break-all text-xs text-n-ruby-11">
            {{ credential.last_error }}
          </div>
          <div class="mt-3 flex flex-wrap gap-2">
            <button
              class="rounded-lg border border-n-weak px-3 py-1.5 text-sm text-n-slate-11 disabled:opacity-50"
              :disabled="testingId === credential.id"
              @click="testConnection(credential)"
            >
              {{ $t('AI_HUB.TEST_CONNECTION') }}
            </button>
            <button
              class="rounded-lg border border-n-weak px-3 py-1.5 text-sm text-n-slate-11 disabled:opacity-50"
              :disabled="discoveringId === credential.id"
              @click="discoverModels(credential)"
            >
              {{ $t('AI_HUB.DISCOVER_MODELS') }}
            </button>
            <button
              class="rounded-lg border border-n-weak px-3 py-1.5 text-sm text-n-slate-11"
              @click="toggleModels(credential)"
            >
              {{
                expandedId === credential.id
                  ? $t('AI_HUB.HIDE_MODELS')
                  : $t('AI_HUB.SHOW_MODELS')
              }}
            </button>
            <button
              class="rounded-lg border border-n-weak px-3 py-1.5 text-sm text-n-slate-11"
              @click="openEditForm(credential)"
            >
              {{ $t('AI_HUB.EDIT') }}
            </button>
            <button
              class="rounded-lg border border-n-ruby-6 px-3 py-1.5 text-sm text-n-ruby-11"
              @click="confirmDelete(credential)"
            >
              {{ $t('AI_HUB.DELETE') }}
            </button>
          </div>
          <div v-if="expandedId === credential.id" class="mt-4">
            <div
              v-if="modelsLoadingId === credential.id"
              class="text-sm text-n-slate-11"
            >
              {{ $t('AI_HUB.LOADING') }}
            </div>
            <div
              v-else-if="!(modelsByCredential[credential.id] || []).length"
              class="text-sm text-n-slate-11"
            >
              {{ $t('AI_HUB.NO_MODELS') }}
            </div>
            <div v-else class="flex flex-col divide-y divide-n-weak">
              <div
                v-for="model in modelsByCredential[credential.id]"
                :key="model.id"
                class="flex flex-wrap items-center gap-2 py-2"
              >
                <span class="min-w-0 break-all text-sm font-medium text-n-slate-12">
                  {{ model.display_name || model.model_id }}
                </span>
                <span
                  v-if="model.is_free"
                  class="rounded-full bg-n-teal-5 px-2 py-0.5 text-xs font-medium text-n-teal-11"
                >
                  {{ $t('AI_HUB.FREE_BADGE') }}
                </span>
                <span
                  v-if="model.stale"
                  class="rounded-full bg-n-amber-5 px-2 py-0.5 text-xs font-medium text-n-amber-11"
                >
                  {{ $t('AI_HUB.STALE_BADGE') }}
                </span>
                <span class="text-xs text-n-slate-10">
                  {{ $t('AI_HUB.CONTEXT_WINDOW') }}:
                  {{ formatContextWindow(model.context_window) }}
                </span>
                <span class="text-xs text-n-slate-10">
                  {{ $t('AI_HUB.USAGE') }}: {{ model.stat.calls }}
                  {{ $t('AI_HUB.CALLS') }} · {{ model.stat.successes }}
                  {{ $t('AI_HUB.SUCCESSES') }} · {{ model.stat.failures }}
                  {{ $t('AI_HUB.FAILURES') }}
                </span>
                <span
                  v-if="model.stat.last_error"
                  class="min-w-0 break-all text-xs text-n-ruby-11"
                >
                  {{ $t('AI_HUB.LAST_ERROR') }}: {{ model.stat.last_error }}
                </span>
                <span class="ml-auto">
                  <Switch
                    v-model="model.enabled"
                    @change="toggleModel(credential, model)"
                  />
                </span>
              </div>
            </div>
          </div>
        </div>
        <div class="rounded-lg border border-n-weak p-4 text-sm text-n-slate-11">
          {{ $t('AI_HUB.RESCUE_MOVED') }}
        </div>
      </div>
    </template>
  </SettingsLayout>
  <Dialog
    ref="confirmDialogRef"
    type="alert"
    :title="$t('AI_HUB.DELETE_CONFIRM_TITLE')"
    :description="$t('AI_HUB.DELETE_CONFIRM')"
    :confirm-button-label="$t('AI_HUB.DELETE')"
    @confirm="deleteCredential"
  />
</template>
