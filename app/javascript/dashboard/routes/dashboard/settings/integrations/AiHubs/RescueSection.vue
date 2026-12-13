<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import AiHubAPI from 'dashboard/api/aiHub';
import { useAlert } from 'dashboard/composables';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

const { t } = useI18n();
const configs = ref([]);
const inboxes = ref([]);
const logsByConfig = ref({});
const sheetsUrl = ref({});
const isSaving = ref(false);

const blankForm = () => ({
  inbox_id: inboxes.value[0]?.id || '',
  enabled: false,
  wait_minutes: 30,
  prompt: '',
  strict_knowledge: true,
  fallback_message: '',
  history_limit: 20,
  consult_leads: true,
  consult_deals: true,
});
const form = ref(blankForm());
const editingId = ref(null);

const load = async () => {
  try {
    const { data } = await AiHubAPI.getRescueConfigs();
    configs.value = data.configs || [];
    inboxes.value = data.inboxes || [];
    if (!editingId.value) form.value = blankForm();
  } catch {
    useAlert(t('AI_HUB.RESCUE_ERROR'));
  }
};

const upsert = config => {
  const index = configs.value.findIndex(c => c.id === config.id);
  configs.value =
    index === -1
      ? [...configs.value, config]
      : configs.value.map((c, i) => (i === index ? config : c));
};

const save = async () => {
  isSaving.value = true;
  try {
    const { data } = editingId.value
      ? await AiHubAPI.updateRescueConfig(editingId.value, form.value)
      : await AiHubAPI.createRescueConfig(form.value);
    upsert(data);
    editingId.value = data.id;
    useAlert(t('AI_HUB.RESCUE_SAVED'));
  } catch {
    useAlert(t('AI_HUB.RESCUE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const edit = config => {
  editingId.value = config.id;
  form.value = { ...config };
};

const remove = async config => {
  try {
    await AiHubAPI.deleteRescueConfig(config.id);
    configs.value = configs.value.filter(c => c.id !== config.id);
    if (editingId.value === config.id) {
      editingId.value = null;
      form.value = blankForm();
    }
  } catch {
    useAlert(t('AI_HUB.RESCUE_ERROR'));
  }
};

const uploadDocument = async (config, event) => {
  const file = event.target.files?.[0];
  event.target.value = '';
  if (!file) return;
  try {
    const { data } = await AiHubAPI.uploadRescueDocument(config.id, file);
    config.documents = [...(config.documents || []), data];
    useAlert(t('AI_HUB.RESCUE_DOC_READY'));
  } catch (error) {
    useAlert(error?.response?.data?.message || t('AI_HUB.RESCUE_ERROR'));
    load();
  }
};

const addSheets = async config => {
  const url = sheetsUrl.value[config.id];
  if (!url) return;
  try {
    const { data } = await AiHubAPI.addRescueSheets(config.id, url);
    config.documents = [...(config.documents || []), data];
    sheetsUrl.value[config.id] = '';
    useAlert(t('AI_HUB.RESCUE_DOC_READY'));
  } catch (error) {
    useAlert(error?.response?.data?.message || t('AI_HUB.RESCUE_ERROR'));
    load();
  }
};

const refreshDocument = async (config, document) => {
  try {
    const { data } = await AiHubAPI.refreshRescueDocument(
      config.id,
      document.id
    );
    config.documents = config.documents.map(d =>
      d.id === data.id ? data : d
    );
  } catch (error) {
    useAlert(error?.response?.data?.message || t('AI_HUB.RESCUE_ERROR'));
    load();
  }
};

const deleteDocument = async (config, document) => {
  try {
    await AiHubAPI.deleteRescueDocument(config.id, document.id);
    config.documents = config.documents.filter(d => d.id !== document.id);
  } catch {
    useAlert(t('AI_HUB.RESCUE_ERROR'));
  }
};

const loadLogs = async config => {
  try {
    const { data } = await AiHubAPI.getRescueLogs(config.id);
    logsByConfig.value = { ...logsByConfig.value, [config.id]: data.logs };
  } catch {
    useAlert(t('AI_HUB.RESCUE_ERROR'));
  }
};

onMounted(load);
</script>

<template>
  <section class="rounded-lg border border-n-weak p-4 flex flex-col gap-4">
    <div>
      <h2 class="text-base font-medium text-n-slate-12">
        {{ $t('AI_HUB.RESCUE_TITLE') }}
      </h2>
      <p class="text-sm text-n-slate-11">{{ $t('AI_HUB.RESCUE_DESC') }}</p>
    </div>

    <div class="flex flex-col gap-3 max-w-xl">
      <label class="flex flex-col gap-1 text-sm text-n-slate-11">
        {{ $t('AI_HUB.RESCUE_INBOX') }}
        <select
          v-model="form.inbox_id"
          class="rounded-lg border border-n-weak bg-n-solid-2 px-3 py-2 text-sm text-n-slate-12"
        >
          <option v-for="inbox in inboxes" :key="inbox.id" :value="inbox.id">
            {{ inbox.name }}
          </option>
        </select>
      </label>
      <Input
        v-model="form.wait_minutes"
        type="number"
        :label="$t('AI_HUB.RESCUE_WAIT')"
        :message="$t('AI_HUB.RESCUE_WAIT_HELP')"
      />
      <label class="flex flex-col gap-1 text-sm text-n-slate-11">
        {{ $t('AI_HUB.RESCUE_PROMPT') }}
        <textarea
          v-model="form.prompt"
          rows="4"
          class="rounded-lg border border-n-weak bg-n-solid-2 px-3 py-2 text-sm text-n-slate-12"
          :placeholder="$t('AI_HUB.RESCUE_PROMPT_PLACEHOLDER')"
        />
      </label>
      <label class="flex items-center gap-2 text-sm text-n-slate-11">
        <Switch v-model="form.strict_knowledge" />
        {{ $t('AI_HUB.RESCUE_STRICT') }}
      </label>
      <label class="flex flex-col gap-1 text-sm text-n-slate-11">
        {{ $t('AI_HUB.RESCUE_FALLBACK') }}
        <textarea
          v-model="form.fallback_message"
          rows="2"
          class="rounded-lg border border-n-weak bg-n-solid-2 px-3 py-2 text-sm text-n-slate-12"
          :placeholder="$t('AI_HUB.RESCUE_FALLBACK_PLACEHOLDER')"
        />
      </label>
      <Input
        v-model="form.history_limit"
        type="number"
        :label="$t('AI_HUB.RESCUE_HISTORY')"
      />
      <label class="flex items-center gap-2 text-sm text-n-slate-11">
        <Switch v-model="form.consult_leads" />
        {{ $t('AI_HUB.RESCUE_CONSULT_LEADS') }}
      </label>
      <label class="flex items-center gap-2 text-sm text-n-slate-11">
        <Switch v-model="form.consult_deals" />
        {{ $t('AI_HUB.RESCUE_CONSULT_DEALS') }}
      </label>
      <label class="flex items-center gap-2 text-sm text-n-slate-11">
        <Switch v-model="form.enabled" />
        {{ $t('AI_HUB.RESCUE_ENABLED') }}
      </label>
      <div class="flex flex-wrap gap-2">
        <button
          class="rounded-lg bg-n-brand px-4 py-2 text-sm font-medium text-n-brand-text disabled:opacity-50"
          :disabled="isSaving || !form.inbox_id"
          @click="save"
        >
          {{ $t('AI_HUB.SAVE') }}
        </button>
        <button
          v-if="editingId"
          class="rounded-lg border border-n-weak px-4 py-2 text-sm text-n-slate-11"
          @click="
            editingId = null;
            form = blankForm();
          "
        >
          {{ $t('AI_HUB.RESCUE_NEW') }}
        </button>
      </div>
    </div>

    <div
      v-for="config in configs"
      :key="config.id"
      class="rounded-lg border border-n-weak p-3 flex flex-col gap-2"
    >
      <div class="flex flex-wrap items-center gap-2">
        <span class="font-medium text-n-slate-12">{{ config.inbox_name }}</span>
        <span
          class="rounded-full px-2 py-0.5 text-xs font-medium"
          :class="
            config.enabled
              ? 'bg-n-teal-5 text-n-teal-11'
              : 'bg-n-slate-6 text-n-slate-11'
          "
        >
          {{
            config.enabled
              ? $t('AI_HUB.STATUS_OK')
              : $t('AI_HUB.STATUS_DISABLED')
          }}
        </span>
        <span class="text-xs text-n-slate-10">
          {{ $t('AI_HUB.RESCUE_WAIT_SUMMARY', { minutes: config.wait_minutes }) }}
        </span>
        <span class="ml-auto flex flex-wrap gap-2">
          <button
            class="rounded-lg border border-n-weak px-3 py-1.5 text-sm text-n-slate-11"
            @click="edit(config)"
          >
            {{ $t('AI_HUB.EDIT') }}
          </button>
          <button
            class="rounded-lg border border-n-weak px-3 py-1.5 text-sm text-n-slate-11"
            @click="loadLogs(config)"
          >
            {{ $t('AI_HUB.RESCUE_LOGS') }}
          </button>
          <button
            class="rounded-lg border border-n-ruby-6 px-3 py-1.5 text-sm text-n-ruby-11"
            @click="remove(config)"
          >
            {{ $t('AI_HUB.DELETE') }}
          </button>
        </span>
      </div>

      <h3 class="text-sm font-medium text-n-slate-12">
        {{ $t('AI_HUB.RESCUE_KNOWLEDGE') }}
      </h3>
      <p class="text-xs text-n-slate-10">{{ $t('AI_HUB.RESCUE_KNOWLEDGE_HELP') }}</p>
      <div
        v-for="document in config.documents"
        :key="document.id"
        class="flex flex-wrap items-center gap-2 text-sm"
      >
        <span class="min-w-0 break-all text-n-slate-12">{{ document.name }}</span>
        <span
          class="rounded-full px-2 py-0.5 text-xs font-medium"
          :class="
            document.status === 'ready'
              ? 'bg-n-teal-5 text-n-teal-11'
              : 'bg-n-ruby-5 text-n-ruby-11'
          "
        >
          {{
            document.status === 'ready'
              ? $t('AI_HUB.RESCUE_DOC_READY')
              : $t('AI_HUB.RESCUE_DOC_ERROR')
          }}
        </span>
        <span v-if="document.error" class="min-w-0 break-all text-xs text-n-ruby-11">
          {{ document.error }}
        </span>
        <span class="ml-auto flex gap-2">
          <button
            class="rounded-lg border border-n-weak px-2 py-1 text-xs text-n-slate-11"
            @click="refreshDocument(config, document)"
          >
            {{ $t('AI_HUB.RESCUE_DOC_REFRESH') }}
          </button>
          <button
            class="rounded-lg border border-n-ruby-6 px-2 py-1 text-xs text-n-ruby-11"
            @click="deleteDocument(config, document)"
          >
            {{ $t('AI_HUB.DELETE') }}
          </button>
        </span>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <label
          class="rounded-lg border border-n-weak px-3 py-1.5 text-sm text-n-slate-11 cursor-pointer"
        >
          {{ $t('AI_HUB.RESCUE_UPLOAD') }}
          <input
            type="file"
            accept=".pdf,.docx,.xlsx,.csv,.txt,.md"
            class="hidden"
            @change="uploadDocument(config, $event)"
          />
        </label>
        <input
          v-model="sheetsUrl[config.id]"
          class="min-w-0 flex-1 rounded-lg border border-n-weak bg-n-solid-2 px-3 py-1.5 text-sm text-n-slate-12"
          :placeholder="$t('AI_HUB.RESCUE_SHEETS_PLACEHOLDER')"
        />
        <button
          class="rounded-lg border border-n-weak px-3 py-1.5 text-sm text-n-slate-11"
          @click="addSheets(config)"
        >
          {{ $t('AI_HUB.RESCUE_SHEETS_ADD') }}
        </button>
      </div>

      <div v-if="logsByConfig[config.id]" class="flex flex-col gap-1">
        <h3 class="text-sm font-medium text-n-slate-12">
          {{ $t('AI_HUB.RESCUE_LOGS') }}
        </h3>
        <p
          v-if="!logsByConfig[config.id].length"
          class="text-sm text-n-slate-11"
        >
          {{ $t('AI_HUB.RESCUE_LOGS_EMPTY') }}
        </p>
        <div
          v-for="log in logsByConfig[config.id]"
          :key="log.id"
          class="text-xs text-n-slate-11 break-words"
        >
          #{{ log.conversation_id }} · {{ log.status }} · {{ log.reason }}
          <span v-if="log.response" class="block text-n-slate-12">
            {{ log.response }}
          </span>
        </div>
      </div>
    </div>
  </section>
</template>
