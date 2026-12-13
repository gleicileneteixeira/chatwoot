<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert, useTrack } from 'dashboard/composables';
import { debounce } from '@chatwoot/utils';
import ContactAPI from 'dashboard/api/contacts';
import AccountActionsAPI from 'dashboard/api/accountActions';
import { CONTACTS_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';

import Button from 'dashboard/components-next/button/Button.vue';
import ContactMergeForm from 'dashboard/components-next/Contacts/ContactsForm/ContactMergeForm.vue';

// Mesclar contatos duplicados a partir do contato principal (este fica):
// escolhe o duplicado na busca, confere na confirmação o que vai junto
// (conversas, negócios, tarefas...) e só então executa. Irreversível.
const props = defineProps({
  primaryContact: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['merged', 'cancel']);

const { t } = useI18n();
const store = useStore();
const uiFlags = useMapGetter('contacts/getUIFlags');

const duplicateContactId = ref(null);
const searchResults = ref([]);
const isSearching = ref(false);
const preview = ref(null);
const isLoadingPreview = ref(false);
const showRequiredError = ref(false);

const isMerging = computed(() => uiFlags.value.isMerging);

const duplicateContactList = computed(() =>
  searchResults.value.map(item => ({
    value: item.id,
    label: `(ID: ${item.id}) ${item.name}`,
    meta: {
      thumbnail: item.thumbnail,
      email: item.email,
      phoneNumber: item.phone_number,
    },
  }))
);

const duplicateContact = computed(
  () =>
    searchResults.value.find(item => item.id === duplicateContactId.value) ||
    null
);

const countRows = computed(() => {
  if (!preview.value) return [];
  const rows = [
    ['CONVERSATIONS', preview.value.conversations_count],
    ['DEALS', preview.value.deals_count],
    ['ADDITIONAL_DEALS', preview.value.additional_deals_count],
    ['TASKS', preview.value.tasks_count],
    ['NOTES', preview.value.notes_count],
    ['SCHEDULED_MESSAGES', preview.value.scheduled_messages_count],
  ];
  return rows
    .filter(([, count]) => count > 0)
    .map(([key, count]) => ({
      key,
      label: t(`CONTACTS_LAYOUT.SIDEBAR.MERGE.COUNTS.${key}`),
      count,
    }));
});

const onContactSearch = debounce(
  async query => {
    isSearching.value = true;
    try {
      const {
        data: { payload },
      } = await ContactAPI.search(query);
      searchResults.value = payload.filter(
        contact => contact.id !== props.primaryContact.id
      );
    } catch (error) {
      useAlert(t('CONTACTS_LAYOUT.SIDEBAR.MERGE.SEARCH_ERROR_MESSAGE'));
    } finally {
      isSearching.value = false;
    }
  },
  300,
  false
);

watch(duplicateContactId, async id => {
  preview.value = null;
  showRequiredError.value = false;
  if (!id) return;
  isLoadingPreview.value = true;
  try {
    const { data } = await AccountActionsAPI.previewMerge(
      props.primaryContact.id,
      id
    );
    // Ignora resposta atrasada se a escolha já mudou.
    if (duplicateContactId.value === id) preview.value = data;
  } catch (error) {
    useAlert(t('CONTACTS_LAYOUT.SIDEBAR.MERGE.PREVIEW_ERROR_MESSAGE'));
  } finally {
    if (duplicateContactId.value === id) isLoadingPreview.value = false;
  }
});

const onMergeContacts = async () => {
  if (!duplicateContactId.value) {
    showRequiredError.value = true;
    return;
  }
  if (!preview.value || isMerging.value) return;

  useTrack(CONTACTS_EVENTS.MERGED_CONTACTS);
  try {
    await store.dispatch('contacts/merge', {
      baseId: props.primaryContact.id,
      mergeeId: duplicateContactId.value,
    });
    useAlert(t('CONTACTS_LAYOUT.SIDEBAR.MERGE.SUCCESS_MESSAGE'));
    emit('merged');
  } catch (error) {
    useAlert(t('CONTACTS_LAYOUT.SIDEBAR.MERGE.ERROR_MESSAGE'));
  }
};
</script>

<template>
  <div class="flex flex-col gap-4 min-w-0">
    <ContactMergeForm
      v-model:duplicate-contact-id="duplicateContactId"
      :primary-contact="primaryContact"
      :duplicate-contact-list="duplicateContactList"
      :is-searching="isSearching"
      :has-error="showRequiredError"
      :error-message="
        showRequiredError
          ? t('CONTACTS_LAYOUT.SIDEBAR.MERGE.DUPLICATE_REQUIRED_ERROR')
          : ''
      "
      @search="onContactSearch"
    />

    <div
      v-if="duplicateContactId"
      class="flex flex-col gap-2 p-3 border rounded-xl border-n-strong bg-n-alpha-1 min-w-0"
    >
      <h5 class="text-sm font-medium text-n-slate-12">
        {{ t('CONTACTS_LAYOUT.SIDEBAR.MERGE.CONFIRM_TITLE') }}
      </h5>
      <p class="text-sm text-n-slate-11 break-words">
        {{
          t('CONTACTS_LAYOUT.SIDEBAR.MERGE.CONFIRM_DESCRIPTION', {
            duplicateName: duplicateContact?.name || '',
            primaryName: primaryContact.name || '',
          })
        }}
      </p>
      <p v-if="isLoadingPreview" class="text-sm text-n-slate-11">
        {{ t('CONTACTS_LAYOUT.SIDEBAR.MERGE.LOADING_PREVIEW') }}
      </p>
      <template v-else-if="preview">
        <ul v-if="countRows.length" class="flex flex-col gap-1">
          <li
            v-for="row in countRows"
            :key="row.key"
            class="flex items-center justify-between gap-2 text-sm text-n-slate-11"
          >
            <span class="min-w-0 break-words">{{ row.label }}</span>
            <span class="font-medium text-n-slate-12">{{ row.count }}</span>
          </li>
          <li
            v-if="preview.labels?.length"
            class="flex items-start justify-between gap-2 text-sm text-n-slate-11"
          >
            <span class="shrink-0">
              {{ t('CONTACTS_LAYOUT.SIDEBAR.MERGE.COUNTS.LABELS') }}
            </span>
            <span class="text-right break-words min-w-0">
              {{ preview.labels.join(', ') }}
            </span>
          </li>
        </ul>
        <p v-else class="text-sm text-n-slate-11">
          {{ t('CONTACTS_LAYOUT.SIDEBAR.MERGE.NOTHING_TO_MOVE') }}
        </p>
      </template>
      <p class="text-sm font-medium text-n-ruby-11 break-words">
        {{ t('CONTACTS_LAYOUT.SIDEBAR.MERGE.IRREVERSIBLE_WARNING') }}
      </p>
    </div>

    <div class="flex flex-col sm:flex-row items-stretch sm:items-center gap-3">
      <Button
        variant="faded"
        color="slate"
        :label="t('CONTACTS_LAYOUT.SIDEBAR.MERGE.BUTTONS.CANCEL')"
        class="w-full bg-n-alpha-2 text-n-blue-11 hover:bg-n-alpha-3"
        @click="emit('cancel')"
      />
      <Button
        :label="t('CONTACTS_LAYOUT.SIDEBAR.MERGE.BUTTONS.CONFIRM')"
        class="w-full"
        :is-loading="isMerging"
        :disabled="isMerging || isLoadingPreview || (!!duplicateContactId && !preview)"
        @click="onMergeContacts"
      />
    </div>
  </div>
</template>
