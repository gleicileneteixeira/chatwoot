<script setup>
import ContactMergeForm from '../ContactMergeForm.vue';
import { contactData, primaryContactList } from './fixtures';

const handleSearch = query => {
  console.log('Searching for:', query);
};

const handleUpdate = value => {
  console.log('Duplicate contact updated:', value);
};
</script>

<template>
  <Story
    title="Components/Contacts/ContactMergeForm"
    :layout="{ type: 'grid', width: '600px' }"
  >
    <Variant title="Default">
      <div class="p-6 border rounded-lg border-n-strong">
        <ContactMergeForm
          :primary-contact="contactData"
          :duplicate-contact-list="primaryContactList"
          :duplicate-contact-id="null"
          :is-searching="false"
          @update:duplicate-contact-id="handleUpdate"
          @search="handleSearch"
        />
      </div>
    </Variant>

    <Variant title="With Selected Duplicate Contact">
      <div class="p-6 border rounded-lg border-n-strong">
        <ContactMergeForm
          :primary-contact="contactData"
          :duplicate-contact-list="primaryContactList"
          :duplicate-contact-id="1"
          :is-searching="false"
          @update:duplicate-contact-id="handleUpdate"
          @search="handleSearch"
        />
      </div>
    </Variant>

    <Variant title="Error State">
      <div class="p-6 border rounded-lg border-n-strong">
        <ContactMergeForm
          :primary-contact="contactData"
          :duplicate-contact-list="primaryContactList"
          :duplicate-contact-id="null"
          :is-searching="false"
          has-error
          error-message="Please select the duplicate contact"
          @update:duplicate-contact-id="handleUpdate"
          @search="handleSearch"
        />
      </div>
    </Variant>

    <Variant title="Empty Duplicate Contact List">
      <div class="p-6 border rounded-lg border-n-strong">
        <ContactMergeForm
          :primary-contact="contactData"
          :primary-contact-list="[]"
          :duplicate-contact-id="null"
          :is-searching="false"
          @update:duplicate-contact-id="handleUpdate"
          @search="handleSearch"
        />
      </div>
    </Variant>
  </Story>
</template>
