<script setup>
import { ref, onMounted } from 'vue';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ConversationFlowsAPI from 'dashboard/api/conversationFlows';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const router = useRouter();
const { t } = useI18n();

const flows = ref([]);
const loading = ref(false);

const loadFlows = async () => {
  loading.value = true;
  try {
    const { data } = await ConversationFlowsAPI.get();
    flows.value = data.payload || data || [];
  } catch {
    useAlert(t('CONVERSATION_FLOW.LIST.LOAD_ERROR'));
  } finally {
    loading.value = false;
  }
};

const openFlow = flow => {
  router.push({ name: 'flows_edit', params: { id: flow.id } });
};

const newFlow = () => {
  router.push({ name: 'flows_new' });
};

const toggleActive = async flow => {
  try {
    await ConversationFlowsAPI.update(flow.id, { active: !flow.active });
    flow.active = !flow.active;
  } catch {
    useAlert(t('CONVERSATION_FLOW.LIST.SAVE_ERROR'));
  }
};

const deleteFlow = async flow => {
  if (!window.confirm(t('CONVERSATION_FLOW.LIST.DELETE_CONFIRM', { name: flow.name }))) return;
  try {
    await ConversationFlowsAPI.delete(flow.id);
    useAlert(t('CONVERSATION_FLOW.LIST.DELETE_SUCCESS'));
    flows.value = flows.value.filter(f => f.id !== flow.id);
  } catch {
    useAlert(t('CONVERSATION_FLOW.LIST.DELETE_ERROR'));
  }
};

const triggerLabel = flow =>
  flow.trigger_type === 'webhook'
    ? t('CONVERSATION_FLOW.LIST.TRIGGER_WEBHOOK')
    : t('CONVERSATION_FLOW.LIST.TRIGGER_CONVERSATION');

onMounted(loadFlows);
</script>

<template>
  <SettingsLayout>
    <BaseSettingsHeader
      :title="t('CONVERSATION_FLOW.LIST.TITLE')"
      :description="t('CONVERSATION_FLOW.LIST.DESCRIPTION')"
    >
      <template #actions>
        <Button :label="t('CONVERSATION_FLOW.LIST.NEW')" icon="i-lucide-plus" @click="newFlow" />
      </template>
    </BaseSettingsHeader>

    <div
      v-if="loading && !flows.length"
      class="py-8 text-center text-sm text-n-slate-11"
    >
      {{ t('CONVERSATION_FLOW.LIST.LOADING') }}
    </div>
    <div
      v-else-if="!flows.length"
      class="rounded-xl border border-n-strong bg-n-background p-8 text-center text-sm text-n-slate-11"
    >
      {{ t('CONVERSATION_FLOW.LIST.EMPTY') }}
    </div>
    <div v-else class="flex flex-col gap-3">
      <div
        v-for="flow in flows"
        :key="flow.id"
        class="flex flex-wrap items-center gap-3 rounded-xl border border-n-strong bg-n-background p-4"
      >
        <button
          type="button"
          class="min-w-0 flex-1 text-left"
          @click="openFlow(flow)"
        >
          <span class="block truncate text-sm font-semibold text-n-slate-12">
            {{ flow.name }}
          </span>
          <span class="mt-0.5 block text-xs text-n-slate-11">
            {{ triggerLabel(flow) }} · {{ flow.steps?.length || 0 }}
            {{ t('CONVERSATION_FLOW.LIST.STEPS') }}
          </span>
        </button>
        <label class="flex cursor-pointer items-center gap-2 text-xs text-n-slate-11">
          <input
            type="checkbox"
            :checked="flow.active"
            class="h-4 w-4 accent-n-brand"
            @change="toggleActive(flow)"
          />
          {{ t('CONVERSATION_FLOW.LIST.ACTIVE') }}
        </label>
        <Button
          variant="secondary"
          :label="t('CONVERSATION_FLOW.LIST.EDIT')"
          @click="openFlow(flow)"
        />
        <Button
          variant="destructive"
          :label="t('CONVERSATION_FLOW.LIST.DELETE')"
          @click="deleteFlow(flow)"
        />
      </div>
    </div>
  </SettingsLayout>
</template>
