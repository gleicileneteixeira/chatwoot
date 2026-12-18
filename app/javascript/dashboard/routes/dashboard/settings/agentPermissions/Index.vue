<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { AGENT_PERMISSION_TABS } from 'dashboard/helper/agentPermissions';
import AgentPermissionsAPI from 'dashboard/api/agentPermissions';
import AgentPermissionProfilesAPI from 'dashboard/api/agentPermissionProfiles';

import Avatar from 'next/avatar/Avatar.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const { t } = useI18n();
const store = useStore();

const isLoading = ref(true);
const savingUserId = ref(null);
const agents = ref([]);
const profiles = ref([]);
const editingProfile = ref(null);
const savingProfile = ref(false);
const inboxes = useMapGetter('inboxes/getInboxes');

const conversationVisibilityOptions = [
  'all',
  'mine',
  'mine_and_unassigned',
];
const dealVisibilityOptions = ['all', 'mine'];

const tabLabel = tab => t(`AGENT_PERMISSIONS.TABS.${tab.toUpperCase()}`);

// Pílula selecionável estilo HubSpot: acesa = tem acesso, apagada = sem.
// Tudo numa tela só por atendente, para selecionar o que quer e o que não quer.
const pillClass = active =>
  active
    ? 'border-n-brand bg-n-brand text-white shadow-sm'
    : 'border-n-weak bg-n-alpha-1 text-n-slate-11 hover:border-n-strong hover:text-n-slate-12';
const pillBase =
  'inline-flex min-h-9 max-w-full cursor-pointer items-center gap-1.5 rounded-full border px-3.5 py-1.5 text-body-main font-medium transition-colors';
const blockedCount = agent =>
  agent.blocked_phones_text.split('\n').filter(line => line.trim()).length;

const loadAgents = async () => {
  isLoading.value = true;
  try {
    const { data } = await AgentPermissionsAPI.get();
    agents.value = (data.payload || []).map(agent => ({
      ...agent,
      tabs: [...(agent.tabs || AGENT_PERMISSION_TABS)],
      inbox_ids: [...(agent.inbox_ids || [])],
      blocked_phones_text: (agent.blocked_phones || []).join('\n'),
      selected_profile_id: agent.agent_permission_profile_id || null,
    }));
  } catch (error) {
    useAlert(t('AGENT_PERMISSIONS.API.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const loadProfiles = async () => {
  try {
    const { data } = await AgentPermissionProfilesAPI.get();
    profiles.value = data.payload || [];
  } catch (error) {
    useAlert(t('AGENT_PERMISSIONS.PROFILES.ERROR'));
  }
};

onMounted(() => {
  store.dispatch('inboxes/get');
  loadAgents();
  loadProfiles();
});

// Perfis: Administrador e Usuário são fixos; os criados pela
// administradora (ex.: Vendedor) escolhem as funções nas pílulas.
const blankProfile = () => ({
  id: null,
  name: '',
  tabs: [...AGENT_PERMISSION_TABS],
  conversation_visibility: 'all',
  deal_visibility: 'all',
  can_delete_deals: false,
});
const startCreateProfile = () => {
  editingProfile.value = blankProfile();
};
const startEditProfile = profile => {
  editingProfile.value = { ...profile, tabs: [...profile.tabs] };
};
const saveProfile = async () => {
  if (!editingProfile.value.name.trim()) return;
  if (!editingProfile.value.tabs.length) {
    useAlert(t('AGENT_PERMISSIONS.API.NO_TAB'));
    return;
  }
  savingProfile.value = true;
  try {
    const payload = {
      name: editingProfile.value.name.trim(),
      tabs: editingProfile.value.tabs,
      conversation_visibility: editingProfile.value.conversation_visibility,
      deal_visibility: editingProfile.value.deal_visibility,
      can_delete_deals: editingProfile.value.can_delete_deals,
    };
    if (editingProfile.value.id) {
      await AgentPermissionProfilesAPI.update(editingProfile.value.id, payload);
    } else {
      await AgentPermissionProfilesAPI.create(payload);
    }
    editingProfile.value = null;
    await Promise.all([loadProfiles(), loadAgents()]);
    useAlert(t('AGENT_PERMISSIONS.PROFILES.SAVED'));
  } catch (error) {
    useAlert(t('AGENT_PERMISSIONS.PROFILES.ERROR'));
  } finally {
    savingProfile.value = false;
  }
};
const deleteProfile = async profile => {
  try {
    await AgentPermissionProfilesAPI.delete(profile.id);
    if (editingProfile.value?.id === profile.id) editingProfile.value = null;
    await Promise.all([loadProfiles(), loadAgents()]);
    useAlert(t('AGENT_PERMISSIONS.PROFILES.DELETED'));
  } catch (error) {
    useAlert(t('AGENT_PERMISSIONS.PROFILES.ERROR'));
  }
};
// Tocar num perfil preenche as pílulas do atendente; salvar aplica.
// Perfil fixo Usuário = tudo liberado, sem vínculo.
const applyProfileToAgent = (agent, profile) => {
  if (!profile) {
    agent.selected_profile_id = null;
    agent.tabs = [...AGENT_PERMISSION_TABS];
    agent.conversation_visibility = 'all';
    agent.deal_visibility = 'all';
    agent.can_delete_deals = false;
    return;
  }
  agent.selected_profile_id = profile.id;
  agent.tabs = [...profile.tabs];
  agent.conversation_visibility = profile.conversation_visibility;
  agent.deal_visibility = profile.deal_visibility;
  agent.can_delete_deals = profile.can_delete_deals;
};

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
      agent_permission_profile_id: agent.selected_profile_id,
    });
    Object.assign(agent, data.payload, {
      tabs: [...data.payload.tabs],
      inbox_ids: [...data.payload.inbox_ids],
      blocked_phones_text: (data.payload.blocked_phones || []).join('\n'),
      selected_profile_id: data.payload.agent_permission_profile_id || null,
    });
    loadProfiles();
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

        <!-- Perfis de permissão: fixos Administrador/Usuário e os
             criados pela administradora (ex.: Vendedor). -->
        <section class="flex flex-col gap-4 rounded-xl border border-n-weak p-4 sm:p-5">
          <div class="flex flex-wrap items-center justify-between gap-3">
            <h2 class="text-heading-2 text-n-slate-12">
              {{ t('AGENT_PERMISSIONS.PROFILES.TITLE') }}
            </h2>
            <Button
              :label="t('AGENT_PERMISSIONS.PROFILES.CREATE')"
              size="sm"
              @click="startCreateProfile"
            />
          </div>
          <p class="text-body-main text-n-slate-11">
            {{ t('AGENT_PERMISSIONS.PROFILES.HINT') }}
          </p>
          <div class="flex flex-wrap gap-2">
            <span :class="[pillBase, pillClass(true)]">
              <span class="i-lucide-lock size-4 shrink-0" />
              {{ t('AGENT_PERMISSIONS.PROFILES.ADMIN') }} —
              {{ t('AGENT_PERMISSIONS.PROFILES.ADMIN_HINT') }}
            </span>
            <span :class="[pillBase, pillClass(true)]">
              <span class="i-lucide-lock size-4 shrink-0" />
              {{ t('AGENT_PERMISSIONS.PROFILES.USER') }} —
              {{ t('AGENT_PERMISSIONS.PROFILES.USER_HINT') }}
            </span>
          </div>
          <div
            v-for="profile in profiles"
            :key="profile.id"
            class="flex flex-wrap items-center gap-2"
          >
            <span :class="[pillBase, pillClass(false)]">
              <span class="truncate">{{ profile.name }}</span>
              <span class="text-n-slate-10">
                ({{
                  t('AGENT_PERMISSIONS.PROFILES.AGENTS_COUNT', {
                    count: profile.agent_count,
                  })
                }})
              </span>
            </span>
            <Button
              :label="t('AGENT_PERMISSIONS.PROFILES.EDIT')"
              size="sm"
              variant="ghost"
              @click="startEditProfile(profile)"
            />
            <Button
              :label="t('AGENT_PERMISSIONS.PROFILES.DELETE')"
              size="sm"
              variant="ghost"
              color="ruby"
              @click="deleteProfile(profile)"
            />
          </div>

          <div
            v-if="editingProfile"
            class="flex flex-col gap-4 rounded-lg border border-n-weak bg-n-alpha-1 p-4"
          >
            <label class="flex flex-col gap-1.5">
              <span class="text-body-main font-medium text-n-slate-12">
                {{ t('AGENT_PERMISSIONS.PROFILES.NAME') }}
              </span>
              <input
                v-model="editingProfile.name"
                type="text"
                class="w-full rounded-lg border border-n-weak bg-n-solid-1 px-3 py-2 text-body-main text-n-slate-12"
                :placeholder="t('AGENT_PERMISSIONS.PROFILES.NAME_PLACEHOLDER')"
              />
            </label>
            <div class="flex flex-col gap-2">
              <h3 class="text-heading-3 text-n-slate-12">
                {{ t('AGENT_PERMISSIONS.PROFILES.FUNCTIONS') }}
                <span class="text-body-main font-normal text-n-slate-11">
                  ({{ editingProfile.tabs.length }}/{{
                    AGENT_PERMISSION_TABS.length
                  }})
                </span>
              </h3>
              <div class="flex flex-wrap gap-2">
                <button
                  v-for="tab in AGENT_PERMISSION_TABS"
                  :key="tab"
                  type="button"
                  :aria-pressed="editingProfile.tabs.includes(tab)"
                  :class="[pillBase, pillClass(editingProfile.tabs.includes(tab))]"
                  @click="toggleValue(editingProfile.tabs, tab)"
                >
                  <span
                    v-if="editingProfile.tabs.includes(tab)"
                    class="i-lucide-check size-4 shrink-0"
                  />
                  <span class="truncate">{{ tabLabel(tab) }}</span>
                </button>
              </div>
            </div>
            <div class="grid grid-cols-1 gap-5 md:grid-cols-2">
              <div class="flex flex-col gap-2">
                <h3 class="text-heading-3 text-n-slate-12">
                  {{ t('AGENT_PERMISSIONS.CONVERSATIONS_TITLE') }}
                </h3>
                <div class="flex flex-wrap gap-2">
                  <button
                    v-for="option in conversationVisibilityOptions"
                    :key="option"
                    type="button"
                    :aria-pressed="editingProfile.conversation_visibility === option"
                    :class="[
                      pillBase,
                      pillClass(editingProfile.conversation_visibility === option),
                    ]"
                    @click="editingProfile.conversation_visibility = option"
                  >
                    <span
                      v-if="editingProfile.conversation_visibility === option"
                      class="i-lucide-check size-4 shrink-0"
                    />
                    <span>
                      {{
                        t(
                          `AGENT_PERMISSIONS.CONVERSATION_VISIBILITY.${option.toUpperCase()}`
                        )
                      }}
                    </span>
                  </button>
                </div>
              </div>
              <div class="flex flex-col gap-2">
                <h3 class="text-heading-3 text-n-slate-12">
                  {{ t('AGENT_PERMISSIONS.DEALS_TITLE') }}
                </h3>
                <div class="flex flex-wrap gap-2">
                  <button
                    v-for="option in dealVisibilityOptions"
                    :key="option"
                    type="button"
                    :aria-pressed="editingProfile.deal_visibility === option"
                    :class="[
                      pillBase,
                      pillClass(editingProfile.deal_visibility === option),
                    ]"
                    @click="editingProfile.deal_visibility = option"
                  >
                    <span
                      v-if="editingProfile.deal_visibility === option"
                      class="i-lucide-check size-4 shrink-0"
                    />
                    <span>
                      {{
                        t(
                          `AGENT_PERMISSIONS.DEAL_VISIBILITY.${option.toUpperCase()}`
                        )
                      }}
                    </span>
                  </button>
                  <button
                    type="button"
                    :aria-pressed="editingProfile.can_delete_deals"
                    :class="[pillBase, pillClass(editingProfile.can_delete_deals)]"
                    @click="editingProfile.can_delete_deals = !editingProfile.can_delete_deals"
                  >
                    <span
                      v-if="editingProfile.can_delete_deals"
                      class="i-lucide-check size-4 shrink-0"
                    />
                    <span>{{ t('AGENT_PERMISSIONS.CAN_DELETE_DEALS') }}</span>
                  </button>
                </div>
              </div>
            </div>
            <div class="flex flex-wrap justify-end gap-2">
              <Button
                :label="t('AGENT_PERMISSIONS.PROFILES.CANCEL')"
                size="sm"
                variant="ghost"
                @click="editingProfile = null"
              />
              <Button
                :label="t('AGENT_PERMISSIONS.PROFILES.SAVE_PROFILE')"
                size="sm"
                :is-loading="savingProfile"
                @click="saveProfile"
              />
            </div>
          </div>
        </section>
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
            <!-- Tela única estilo HubSpot: pílula acesa = tem acesso,
                 apagada = não tem. Toca para ligar/desligar. -->
            <p class="text-body-main text-n-slate-11">
              {{ t('AGENT_PERMISSIONS.PILLS_HINT') }}
            </p>

            <div class="flex flex-col gap-2">
              <h2 class="text-heading-3 text-n-slate-12">
                {{ t('AGENT_PERMISSIONS.PROFILES.APPLY_TITLE') }}
              </h2>
              <p class="text-body-main text-n-slate-11">
                {{ t('AGENT_PERMISSIONS.PROFILES.APPLY_HINT') }}
              </p>
              <div class="flex flex-wrap gap-2">
                <button
                  type="button"
                  :aria-pressed="!agent.selected_profile_id"
                  :class="[pillBase, pillClass(!agent.selected_profile_id)]"
                  @click="applyProfileToAgent(agent, null)"
                >
                  <span
                    v-if="!agent.selected_profile_id"
                    class="i-lucide-check size-4 shrink-0"
                  />
                  <span>{{ t('AGENT_PERMISSIONS.PROFILES.USER') }}</span>
                </button>
                <button
                  v-for="profile in profiles"
                  :key="profile.id"
                  type="button"
                  :aria-pressed="agent.selected_profile_id === profile.id"
                  :class="[
                    pillBase,
                    pillClass(agent.selected_profile_id === profile.id),
                  ]"
                  @click="applyProfileToAgent(agent, profile)"
                >
                  <span
                    v-if="agent.selected_profile_id === profile.id"
                    class="i-lucide-check size-4 shrink-0"
                  />
                  <span class="truncate">{{ profile.name }}</span>
                </button>
              </div>
            </div>

            <div class="flex flex-col gap-2">
              <h2 class="text-heading-3 text-n-slate-12">
                {{ t('AGENT_PERMISSIONS.TABS_TITLE') }}
                <span class="text-body-main font-normal text-n-slate-11">
                  ({{ agent.tabs.length }}/{{ AGENT_PERMISSION_TABS.length }})
                </span>
              </h2>
              <div class="flex flex-wrap gap-2">
                <button
                  v-for="tab in AGENT_PERMISSION_TABS"
                  :key="tab"
                  type="button"
                  :aria-pressed="agent.tabs.includes(tab)"
                  :class="[pillBase, pillClass(agent.tabs.includes(tab))]"
                  @click="toggleValue(agent.tabs, tab); agent.selected_profile_id = null"
                >
                  <span
                    v-if="agent.tabs.includes(tab)"
                    class="i-lucide-check size-4 shrink-0"
                  />
                  <span class="truncate">{{ tabLabel(tab) }}</span>
                </button>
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
                <span
                  v-if="sortedInboxes.length"
                  class="text-body-main font-normal text-n-slate-11"
                >
                  ({{ agent.inbox_ids.length }}/{{ sortedInboxes.length }})
                </span>
              </h2>
              <p class="text-body-main text-n-slate-11">
                {{ t('AGENT_PERMISSIONS.INBOXES_HINT') }}
              </p>
              <div v-if="sortedInboxes.length" class="flex flex-wrap gap-2">
                <button
                  v-for="inbox in sortedInboxes"
                  :key="inbox.id"
                  type="button"
                  :aria-pressed="agent.inbox_ids.includes(inbox.id)"
                  :class="[pillBase, pillClass(agent.inbox_ids.includes(inbox.id))]"
                  @click="toggleValue(agent.inbox_ids, inbox.id)"
                >
                  <span
                    v-if="agent.inbox_ids.includes(inbox.id)"
                    class="i-lucide-check size-4 shrink-0"
                  />
                  <span class="min-w-0 truncate">{{ inbox.name }}</span>
                </button>
              </div>
              <p v-else class="text-body-main text-n-slate-11">
                {{ t('AGENT_PERMISSIONS.INBOXES_EMPTY') }}
              </p>
            </div>

            <div class="grid grid-cols-1 gap-5 md:grid-cols-2">
              <div class="flex flex-col gap-2">
                <h2 class="text-heading-3 text-n-slate-12">
                  {{ t('AGENT_PERMISSIONS.CONVERSATIONS_TITLE') }}
                </h2>
                <div class="flex flex-wrap gap-2">
                  <button
                    v-for="option in conversationVisibilityOptions"
                    :key="option"
                    type="button"
                    :aria-pressed="agent.conversation_visibility === option"
                    :class="[
                      pillBase,
                      pillClass(agent.conversation_visibility === option),
                    ]"
                    @click="agent.conversation_visibility = option; agent.selected_profile_id = null"
                  >
                    <span
                      v-if="agent.conversation_visibility === option"
                      class="i-lucide-check size-4 shrink-0"
                    />
                    <span>
                      {{
                        t(
                          `AGENT_PERMISSIONS.CONVERSATION_VISIBILITY.${option.toUpperCase()}`
                        )
                      }}
                    </span>
                  </button>
                </div>
              </div>

              <div v-if="hasKanban(agent)" class="flex flex-col gap-2">
                <h2 class="text-heading-3 text-n-slate-12">
                  {{ t('AGENT_PERMISSIONS.DEALS_TITLE') }}
                </h2>
                <div class="flex flex-wrap gap-2">
                  <button
                    v-for="option in dealVisibilityOptions"
                    :key="option"
                    type="button"
                    :aria-pressed="agent.deal_visibility === option"
                    :class="[pillBase, pillClass(agent.deal_visibility === option)]"
                    @click="agent.deal_visibility = option; agent.selected_profile_id = null"
                  >
                    <span
                      v-if="agent.deal_visibility === option"
                      class="i-lucide-check size-4 shrink-0"
                    />
                    <span>
                      {{
                        t(
                          `AGENT_PERMISSIONS.DEAL_VISIBILITY.${option.toUpperCase()}`
                        )
                      }}
                    </span>
                  </button>
                  <button
                    type="button"
                    :aria-pressed="agent.can_delete_deals"
                    :class="[pillBase, pillClass(agent.can_delete_deals)]"
                    @click="agent.can_delete_deals = !agent.can_delete_deals; agent.selected_profile_id = null"
                  >
                    <span
                      v-if="agent.can_delete_deals"
                      class="i-lucide-check size-4 shrink-0"
                    />
                    <span>{{ t('AGENT_PERMISSIONS.CAN_DELETE_DEALS') }}</span>
                  </button>
                </div>
              </div>
            </div>

            <div class="flex flex-col gap-2">
              <h2 class="text-heading-3 text-n-slate-12">
                {{ t('AGENT_PERMISSIONS.BLOCKED_PHONES_TITLE') }}
                <span
                  v-if="blockedCount(agent)"
                  class="text-body-main font-normal text-n-slate-11"
                >
                  ({{ blockedCount(agent) }})
                </span>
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
