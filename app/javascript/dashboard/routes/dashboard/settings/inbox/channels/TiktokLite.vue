<script setup>
import { ref, computed } from 'vue';
import { useVuelidate } from '@vuelidate/core';
import { required } from '@vuelidate/validators';
import { useI18n } from 'vue-i18n';
import { useStore, useStoreGetters } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import router from '../../../../index';
import PageHeader from '../../SettingsSubPageHeader.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import AccessToken from 'dashboard/routes/dashboard/settings/profile/AccessToken.vue';

const DEFAULT_BRIDGE_URL = 'https://tiktok-ponte.bigcreditos.com.br';

const { t } = useI18n();
const store = useStore();
const getters = useStoreGetters();
const uiFlags = getters['inboxes/getUIFlags'];

const channelName = ref('');
const bridgeUrl = ref(DEFAULT_BRIDGE_URL);
const statusToken = ref('');
const createdInbox = ref(null);
const isRetrying = ref(false);

const rules = {
  channelName: { required },
  bridgeUrl: {
    required,
    isHttpUrl: value => value?.startsWith('http'),
  },
};
const v$ = useVuelidate(rules, { channelName, bridgeUrl });

const normalizedBridgeUrl = computed(() =>
  bridgeUrl.value.trim().replace(/\/$/, '')
);
const webhookUrl = computed(
  () => `${normalizedBridgeUrl.value}/webhook/chatwoot`
);

const createdWebhookUrl = computed(
  () => createdInbox.value?.webhook_url || ''
);
const registrationStatus = computed(
  () => createdInbox.value?.bridge_registration_status || ''
);
const createdIdentifier = computed(
  () => createdInbox.value?.inbox_identifier || ''
);
const createdSecret = computed(() => createdInbox.value?.secret || '');
const storedBridgeUrl = computed(
  () => createdInbox.value?.additional_attributes?.bridge_url || ''
);
const storedStatusToken = computed(
  () =>
    createdInbox.value?.additional_attributes?.bridge_status_token || ''
);
const statusUrl = computed(() => {
  if (!storedBridgeUrl.value) return '';
  return storedStatusToken.value
    ? `${storedBridgeUrl.value}/?token=${storedStatusToken.value}`
    : `${storedBridgeUrl.value}/`;
});

const createChannel = async () => {
  v$.value.$touch();
  if (v$.value.$invalid) {
    return;
  }

  try {
    const inbox = await store.dispatch('inboxes/createChannel', {
      name: channelName.value.trim(),
      channel: {
        type: 'tiktok_lite',
        webhook_url: webhookUrl.value,
        additional_attributes: {
          bridge_url: normalizedBridgeUrl.value,
          bridge_status_token: statusToken.value.trim(),
        },
      },
    });
    createdInbox.value = inbox;
  } catch (error) {
    useAlert(
      error.message || t('INBOX_MGMT.ADD.TIKTOK_LITE.ERROR_MESSAGE')
    );
  }
};

const copyField = async value => {
  await copyTextToClipboard(value);
  useAlert(t('INBOX_MGMT.ADD.TIKTOK_LITE.COPIED'));
};

const retryRegistration = async () => {
  isRetrying.value = true;
  try {
    const data = await store.dispatch(
      'inboxes/retryTiktokLiteRegistration',
      createdInbox.value.id
    );
    createdInbox.value = {
      ...createdInbox.value,
      bridge_registration_status: data?.bridge_registration_status,
      bridge_error: data?.bridge_error,
    };
  } catch (error) {
    useAlert(t('INBOX_MGMT.ADD.TIKTOK_LITE.RETRY_ERROR'));
  } finally {
    isRetrying.value = false;
  }
};

const goToAddAgents = () => {
  router.replace({
    name: 'settings_inboxes_add_agents',
    params: {
      page: 'new',
      inbox_id: createdInbox.value.id,
    },
  });
};
</script>

<template>
  <div class="h-full w-full p-6 col-span-6">
    <PageHeader
      :header-title="
        createdInbox
          ? $t('INBOX_MGMT.ADD.TIKTOK_LITE.CREATED_TITLE')
          : $t('INBOX_MGMT.ADD.TIKTOK_LITE.TITLE')
      "
      :header-content="
        createdInbox
          ? $t('INBOX_MGMT.ADD.TIKTOK_LITE.CREATED_DESC')
          : $t('INBOX_MGMT.ADD.TIKTOK_LITE.DESC')
      "
    />
    <form
      v-if="!createdInbox"
      class="flex flex-wrap flex-col mx-0"
      @submit.prevent="createChannel()"
    >
      <div class="flex-shrink-0 flex-grow-0">
        <label :class="{ error: v$.channelName.$error }">
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.CHANNEL_NAME.LABEL') }}
          <input
            v-model="channelName"
            type="text"
            :placeholder="
              $t('INBOX_MGMT.ADD.TIKTOK_LITE.CHANNEL_NAME.PLACEHOLDER')
            "
            @blur="v$.channelName.$touch"
          />
          <span v-if="v$.channelName.$error" class="message">{{
            $t('INBOX_MGMT.ADD.TIKTOK_LITE.CHANNEL_NAME.ERROR')
          }}</span>
        </label>
      </div>

      <div class="flex-shrink-0 flex-grow-0">
        <label :class="{ error: v$.bridgeUrl.$error }">
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.BRIDGE_URL.LABEL') }}
          <input
            v-model="bridgeUrl"
            type="text"
            :placeholder="
              $t('INBOX_MGMT.ADD.TIKTOK_LITE.BRIDGE_URL.PLACEHOLDER')
            "
            @blur="v$.bridgeUrl.$touch"
          />
          <span v-if="v$.bridgeUrl.$error" class="message">{{
            $t('INBOX_MGMT.ADD.TIKTOK_LITE.BRIDGE_URL.ERROR')
          }}</span>
        </label>
        <p class="help-text">
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.BRIDGE_URL.SUBTITLE') }}
        </p>
      </div>

      <div class="flex-shrink-0 flex-grow-0">
        <label>
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.STATUS_TOKEN.LABEL') }}
          <input
            v-model="statusToken"
            type="text"
            :placeholder="
              $t('INBOX_MGMT.ADD.TIKTOK_LITE.STATUS_TOKEN.PLACEHOLDER')
            "
          />
        </label>
        <p class="help-text">
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.STATUS_TOKEN.SUBTITLE') }}
        </p>
      </div>

      <div class="w-full mt-4">
        <NextButton
          :is-loading="uiFlags.isCreating"
          type="submit"
          solid
          blue
          :label="$t('INBOX_MGMT.ADD.TIKTOK_LITE.SUBMIT_BUTTON')"
        />
      </div>
    </form>

    <div v-else class="flex flex-wrap flex-col mx-0 gap-4">
      <div
        v-if="registrationStatus === 'registered'"
        class="flex items-center gap-3 px-3 py-2 text-sm border rounded-xl bg-n-teal-3 border-n-teal-4 text-n-teal-11"
      >
        <span>{{
          $t('INBOX_MGMT.ADD.TIKTOK_LITE.BRIDGE_REGISTERED')
        }}</span>
      </div>

      <div
        v-if="registrationStatus === 'failed'"
        class="flex items-center justify-between gap-3 px-3 py-2 text-sm border rounded-xl bg-n-amber-3 border-n-amber-4 text-n-amber-11"
      >
        <span>{{
          $t('INBOX_MGMT.ADD.TIKTOK_LITE.BRIDGE_REGISTRATION_FAILED')
        }}</span>
        <NextButton
          slate
          outline
          type="button"
          :is-loading="isRetrying"
          :label="$t('INBOX_MGMT.ADD.TIKTOK_LITE.RETRY_BUTTON')"
          @click="retryRegistration()"
        />
      </div>

      <div class="flex-shrink-0 flex-grow-0">
        <label>
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.WEBHOOK_URL_LABEL') }}
          <div class="flex flex-row gap-2">
            <woot-input
              :model-value="createdWebhookUrl"
              class="flex-1 [&>input]:!mb-0"
              readonly
            />
            <NextButton
              slate
              outline
              type="button"
              icon="i-lucide-copy"
              :label="$t('PROFILE_SETTINGS.FORM.ACCESS_TOKEN.COPY')"
              @click="copyField(createdWebhookUrl)"
            />
          </div>
        </label>
      </div>

      <div class="flex-shrink-0 flex-grow-0">
        <label>
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.IDENTIFIER_LABEL') }}
          <div class="flex flex-row gap-2">
            <woot-input
              :model-value="createdIdentifier"
              class="flex-1 [&>input]:!mb-0"
              readonly
            />
            <NextButton
              slate
              outline
              type="button"
              icon="i-lucide-copy"
              :label="$t('PROFILE_SETTINGS.FORM.ACCESS_TOKEN.COPY')"
              @click="copyField(createdIdentifier)"
            />
          </div>
        </label>
      </div>

      <div class="flex-shrink-0 flex-grow-0">
        <label>
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.SECRET_LABEL') }}
          <AccessToken
            :value="createdSecret"
            :show-reset-button="false"
            @on-copy="copyField"
          />
        </label>
      </div>

      <div class="flex-shrink-0 flex-grow-0">
        <a
          :href="statusUrl"
          target="_blank"
          rel="noopener"
          class="text-xs font-medium text-n-slate-11 hover:underline break-all"
        >
          {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.LOGIN.STATUS_LINK_FALLBACK') }}
        </a>
        <p v-if="!storedStatusToken" class="help-text">
          {{
            $t('INBOX_MGMT.ADD.TIKTOK_LITE.STATUS_LINK_HINT', {
              url: storedBridgeUrl,
            })
          }}
        </p>
      </div>

      <div class="w-full mt-4">
        <NextButton
          solid
          blue
          :label="$t('INBOX_MGMT.ADD.TIKTOK_LITE.CONTINUE_BUTTON')"
          @click="goToAddAgents()"
        />
      </div>
    </div>
  </div>
</template>
