<script setup>
import { useI18n } from 'vue-i18n';
import ContactMergePanel from 'dashboard/components-next/Contacts/ContactsForm/ContactMergePanel.vue';

defineProps({
  selectedContact: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['resetTab']);

const { t } = useI18n();
</script>

<template>
  <div class="flex flex-col gap-6 px-6 min-w-0">
    <div class="flex flex-col gap-2">
      <h4 class="text-base text-n-slate-12">
        {{ t('CONTACTS_LAYOUT.SIDEBAR.MERGE.TITLE') }}
      </h4>
      <p class="text-sm text-n-slate-11">
        {{ t('CONTACTS_LAYOUT.SIDEBAR.MERGE.DESCRIPTION') }}
      </p>
    </div>
    <!-- O contato aberto é o principal e fica: depois de mesclar, volta
         para a primeira aba do mesmo contato (atualização parcial). -->
    <ContactMergePanel
      :key="selectedContact.id"
      :primary-contact="selectedContact"
      @merged="emit('resetTab')"
      @cancel="emit('resetTab')"
    />
  </div>
</template>
