<script setup>
import { useI18n } from 'vue-i18n';
import Popover from 'dashboard/components-next/popover/Popover.vue';
import ContactMergePanel from 'dashboard/components-next/Contacts/ContactsForm/ContactMergePanel.vue';

defineProps({
  primaryContact: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['close']);

const { t } = useI18n();
</script>

<template>
  <Popover @hide="$emit('close')">
    <slot name="trigger" />
    <template #content="{ hide }">
      <div class="w-[calc(100vw-2rem)] max-w-96 p-6 flex flex-col gap-4 min-w-0">
        <div class="flex flex-col gap-2">
          <h3 class="text-base font-medium leading-6 text-n-slate-12">
            {{ t('MERGE_CONTACTS.TITLE') }}
          </h3>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('CONTACTS_LAYOUT.SIDEBAR.MERGE.DESCRIPTION') }}
          </p>
        </div>
        <ContactMergePanel
          :key="primaryContact.id"
          :primary-contact="primaryContact"
          @merged="
            hide();
            emit('close');
          "
          @cancel="hide"
        />
      </div>
    </template>
  </Popover>
</template>
