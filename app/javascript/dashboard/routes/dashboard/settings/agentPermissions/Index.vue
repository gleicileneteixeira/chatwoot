<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { AGENT_PERMISSION_TABS } from 'dashboard/helper/agentPermissions';
import AgentPermissionsAPI from 'dashboard/api/agentPermissions';

import Avatar from 'next/avatar/Avatar.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const { t } = useI18n();
const store = useStore();

const isLoading = ref(true);
const savingUserId = ref(null);
const agents = ref([]);
const inboxes = useMapGetter('inboxes/getInboxes');

const conversationVisibilityOptions = [
  'all',
  'mine',
  'mine_and_unassigned',
];
const dealVisibilityOptions = ['all', 'mine'];

const tabLabel = tab => t(`AGENT_PERMISSIONS.TABS.${tab.toUpperCase()}`);

const loadAgents = async () => {
  isLoading.value = true;
  try {
    const { data } = await AgentPermissionsAPI.get();
    agents.value = (data.payload || []).map(agent => ({
      ...agent,
      tabs: [...(agent.tabs || AGENT_PERMISSION_TABS)],
      inbox_ids: [...(agent.inbox_ids || [])],
      blocked_phones_text: (agent.blocked_phones || []).join('\n'),
    }));
  } catch (error) {
    useAlert(t('AGENT_PERMISSIONS.API.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

onMounted(() => {
  store.dispatch('inboxes/get');
  loadAgents();
});

const toggleValue = (list, value) => {
  const index = list.indexOf(value);
  if (index >= 0) list.splice(index, 1);
  else list.push(value);
};

const isAdmin = agent => agent.role === 'administrator';
const hasKanban = agent => agent.tabs.includes('kanban');
const groupsWithoutConversations = agent =>
  agent.tabs.includes('groups') && !agent.tabs.includes('conversations');

const saveAgent = async agent => {
  if (!agent.tabs.length) {
    useAlert(t('AGENT_PERMISSIONS.API.NO_TAB'));
    return;
  }

  savingUserId.value = agent.user_id;
  try {
    const { data } = await AgentPermissionsAPI.update(agent.user_id, {
      tabs: agent.tabs,
      conversation_visibility: agent.conversation_visibility,
      deal_visibility: agent.deal_visibility,
      can_delete_deals: agent.can_delete_deals,
      blocked_phones: agent.blocked_phones_text,
      inbox_ids: agent.inbox_ids,
    });
    Object.assign(agent, data.payload, {
      tabs: [...data.payload.tabs],
      inbox_ids: [...data.payload.inbox_ids],
      blocked_phones_text: (data.payload.blocked_phones || []).join('\n'),
    });
    useAlert(t('AGENT_PERMISSIONS.API.SUCCESS'));
  } catch (error) {
    useAlert(t('AGENT_PERMISSIONS.API.ERROR'));
  } finally {
    savingUserId.value = null;
  }
};

const sortedInboxes = computed(() =>
  [...(inboxes.value || [])].sort((a, b) => a.name.localeCompare(b.name))
);
</script>

<template>
  <SettingsLayout
    :is-loading="isLoading"
    :loading-message="t('AGENT_PERMISSIONS.LOADING')"
    :no-records-found="!isLoading && !agents.length"
    :no-records-message="t('AGENT_PERMISSIONS.EMPTY')"
  >
    <template #header>
      <BaseSettingsHeader
        :title="t('AGENT_PERMISSIONS.HEADER')"
        :description="t('AGENT_PERMISSIONS.DESCRIPTION')"
      />
    </template>
    <template #body>
      <div class="flex flex-col gap-6 pb-8">
        <section
          v-for="agent in agents"
          :key="agent.user_id"
          class="flex flex-col gap-5 rounded-xl border border-n-weak p-4 sm:p-5"
        >
          <div class="flex flex-wrap items-center gap-3">
            <Avatar
              :src="agent.avatar_url"
              :name="agent.name"
              :size="40"
              hide-offline-status
            />
            <div class="flex min-w-0 flex-col">
              <span class="truncate text-heading-3 text-n-slate-12">
                {{ agent.name }}
              </span>
              <span class="truncate text-body-main text-n-slate-11">
                {{ agent.email }}
              </span>
            </div>
            <span
              v-if="isAdmin(agent)"
              class="rounded-full bg-n-alpha-2 px-2.5 py-1 text-xs font-medium text-n-slate-11"
            >
              {{ t('AGENT_PERMISSIONS.ADMIN_FULL_ACCESS') }}
            </span>
          </div>

          <template v-if="!isAdmin(agent)">
            <div class="flex flex-col gap-2">
              <h2 class="text-heading-3 text-n-slate-12">
                {{ t('AGENT_PERMISSIONS.TABS_TITLE') }}
              </h2>
              <div class="grid grid-cols-2 gap-2 sm:grid-cols-4">
                <label
                  v-for="tab in AGENT_PERMISSION_TABS"
                  :key="tab"
                  class="flex min-h-10 cursor-pointer items-center gap-2 rounded-lg border border-n-weak px-3 py-2 text-body-main text-n-slate-12"
                >
                  <input
                    type="checkbox"
                    class="h-4 w-4 shrink-0 accent-n-brand"
                    :checked="agent.tabs.includes(tab)"
                    @change="toggleValue(agent.tabs, tab)"
                  />
                  <span>{{ tabLabel(tab) }}</span>
                </label>
              </div>
              <p
                v-if="groupsWithoutConversations(agent)"
                class="text-body-main text-n-slate-11"
              >
                {{ t('AGENT_PERMISSIONS.GROUPS_HINT') }}
              </p>
            </div>

            <div class="flex flex-col gap-2">
              <h2 class="text-heading-3 text-n-slate-12">
                {{ t('AGENT_PERMISSIONS.INBOXES_TITLE') }}
              </h2>
              <p class="text-body-main text-n-slate-11">
                {{ t('AGENT_PERMISSIONS.INBOXES_HINT') }}
              </p>
              <div
                v-if="sortedInboxes.length"
                class="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3"
              >
                <label
                  v-for="inbox in sortedInboxes"
                  :key="inbox.id"
                  class="flex min-h-10 cursor-pointer items-center gap-2 rounded-lg border border-n-weak px-3 py-2 text-body-main text-n-slate-12"
                >
                  <input
                    type="checkbox"
                    class="h-4 w-4 shrink-0 accent-n-brand"
                    :checked="agent.inbox_ids.includes(inbox.id)"
                    @change="toggleValue(agent.inbox_ids, inbox.id)"
                  />
                  <span class="min-w-0 truncate">{{ inbox.name }}</span>
                </label>
              </div>
              <p v-else class="text-body-main text-n-slate-11">
                {{ t('AGENT_PERMISSIONS.INBOXES_EMPTY') }}
              </p>
            </div>

            <div class="grid grid-cols-1 gap-5 md:grid-cols-2">
              <fieldset class="flex flex-col gap-2">
                <legend class="mb-2 text-heading-3 text-n-slate-12">
                  {{ t('AGENT_PERMISSIONS.CONVERSATIONS_TITLE') }}
                </legend>
                <label
                  v-for="option in conversationVisibilityOptions"
                  :key="option"
                  class="flex min-h-10 cursor-pointer items-center gap-2 rounded-lg border border-n-weak px-3 py-2 text-body-main text-n-slate-12"
                >
                  <input
                    v-model="agent.conversation_visibility"
                    type="radio"
                    class="h-4 w-4 shrink-0 accent-n-brand"
                    :name="`conversation-visibility-${agent.user_id}`"
                    :value="option"
                  />
                  <span>
                    {{
                      t(
                        `AGENT_PERMISSIONS.CONVERSATION_VISIBILITY.${option.toUpperCase()}`
                      )
                    }}
                  </span>
                </label>
              </fieldset>

              <fieldset v-if="hasKanban(agent)" class="flex flex-col gap-2">
                <legend class="mb-2 text-heading-3 text-n-slate-12">
                  {{ t('AGENT_PERMISSIONS.DEALS_TITLE') }}
                </legend>
                <label
                  v-for="option in dealVisibilityOptions"
                  :key="option"
                  class="flex min-h-10 cursor-pointer items-center gap-2 rounded-lg border border-n-weak px-3 py-2 text-body-main text-n-slate-12"
                >
                  <input
                    v-model="agent.deal_visibility"
                    type="radio"
                    class="h-4 w-4 shrink-0 accent-n-brand"
                    :name="`deal-visibility-${agent.user_id}`"
                    :value="option"
                  />
                  <span>
                    {{
                      t(
                        `AGENT_PERMISSIONS.DEAL_VISIBILITY.${option.toUpperCase()}`
                      )
                    }}
                  </span>
                </label>
                <label
                  class="flex min-h-10 cursor-pointer items-center gap-2 rounded-lg border border-n-weak px-3 py-2 text-body-main text-n-slate-12"
                >
                  <input
                    v-model="agent.can_delete_deals"
                    type="checkbox"
                    class="h-4 w-4 shrink-0 accent-n-brand"
                  />
                  <span>{{ t('AGENT_PERMISSIONS.CAN_DELETE_DEALS') }}</span>
                </label>
              </fieldset>
            </div>

            <div class="flex flex-col gap-2">
              <h2 class="text-heading-3 text-n-slate-12">
                {{ t('AGENT_PERMISSIONS.BLOCKED_PHONES_TITLE') }}
              </h2>
              <p class="text-body-main text-n-slate-11">
                {{ t('AGENT_PERMISSIONS.BLOCKED_PHONES_HINT') }}
              </p>
              <textarea
                v-model="agent.blocked_phones_text"
                rows="3"
                class="w-full rounded-lg border border-n-weak bg-n-alpha-1 px-3 py-2 text-body-main text-n-slate-12"
                :placeholder="t('AGENT_PERMISSIONS.BLOCKED_PHONES_PLACEHOLDER')"
              />
            </div>

            <div class="flex justify-end">
              <Button
                :label="t('AGENT_PERMISSIONS.SAVE')"
                size="sm"
                :is-loading="savingUserId === agent.user_id"
                @click="saveAgent(agent)"
              />
            </div>
          </template>
        </section>
      </div>
    </template>
  </SettingsLayout>
</template>
