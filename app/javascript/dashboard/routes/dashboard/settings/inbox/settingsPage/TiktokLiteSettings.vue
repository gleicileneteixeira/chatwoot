<script setup>
import { ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TiktokLiteLogin from '../channels/TiktokLiteLogin.vue';

const props = defineProps({
  inbox: {
    type: Object,
    required: true,
  },
});

const { t } = useI18n();
const store = useStore();

const showLogin = ref(false);
const registrationStatus = ref('');
const registrationError = ref('');
const isCheckingRegistration = ref(false);
const isOpeningBridgePage = ref(false);

// O cadastro na ponte não fica guardado no Chatwoot: a única forma de
// saber o estado é tentar cadastrar de novo. A ação é idempotente (só
// grava os mesmos identifier/secret na ponte) e é a mesma do botão
// "Tentar conectar de novo" da tela de criação.
const checkRegistration = async () => {
  isCheckingRegistration.value = true;
  try {
    const data = await store.dispatch(
      'inboxes/retryTiktokLiteRegistration',
      props.inbox.id
    );
    registrationStatus.value = data?.bridge_registration_status || '';
    registrationError.value = data?.bridge_error || '';
  } catch (error) {
    useAlert(t('INBOX_MGMT.ADD.TIKTOK_LITE.RETRY_ERROR'));
  } finally {
    isCheckingRegistration.value = false;
  }
};

// Abre a página da ponte em nova guia, já com o token: a URL só é
// pedida no clique e nunca aparece em texto na tela (print não vaza
// o token). A guia em branco abre antes da busca para o navegador
// não bloquear como pop-up; sem token, fecha e avisa onde preencher.
const openBridgePage = async () => {
  const tab = window.open('', '_blank');
  isOpeningBridgePage.value = true;
  try {
    const data = await store.dispatch(
      'inboxes/getTiktokLiteBridgePageUrl',
      props.inbox.id
    );
    if (!data?.url) {
      tab?.close();
      useAlert(t('INBOX_MGMT.ADD.TIKTOK_LITE.SETTINGS.BRIDGE_PAGE_ERROR'));
      return;
    }
    if (tab) {
      tab.opener = null;
      tab.location.href = data.url;
    } else {
      window.open(data.url, '_blank', 'noopener');
    }
  } catch (error) {
    tab?.close();
    useAlert(t('INBOX_MGMT.ADD.TIKTOK_LITE.SETTINGS.BRIDGE_PAGE_ERROR'));
  } finally {
    isOpeningBridgePage.value = false;
  }
};

onMounted(checkRegistration);
</script>

<template>
  <div class="flex flex-col gap-4">
    <h3 class="text-sm font-medium text-n-slate-12">
      {{ $t('INBOX_MGMT.TABS.TIKTOK_LITE_LOGIN') }}
    </h3>
    <p class="text-sm text-n-slate-11">
      {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.SETTINGS.DESC') }}
    </p>

    <p v-if="isCheckingRegistration" class="text-sm text-n-slate-11">
      {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.SETTINGS.CHECKING') }}
    </p>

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
      <span>
        {{ $t('INBOX_MGMT.ADD.TIKTOK_LITE.BRIDGE_REGISTRATION_FAILED') }}
        <span v-if="registrationError" class="block">
          {{
            $t('INBOX_MGMT.ADD.TIKTOK_LITE.SETTINGS.BRIDGE_ERROR_DETAIL', {
              error: registrationError,
            })
          }}
        </span>
      </span>
      <NextButton
        slate
        outline
        type="button"
        :is-loading="isCheckingRegistration"
        :label="$t('INBOX_MGMT.ADD.TIKTOK_LITE.RETRY_BUTTON')"
        @click="checkRegistration()"
      />
    </div>

    <div
      v-if="registrationStatus === 'skipped'"
      class="flex items-center gap-3 px-3 py-2 text-sm border rounded-xl bg-n-amber-3 border-n-amber-4 text-n-amber-11"
    >
      <span>{{
        $t('INBOX_MGMT.ADD.TIKTOK_LITE.SETTINGS.NO_TOKEN')
      }}</span>
    </div>

    <div class="flex flex-wrap gap-2">
      <NextButton
        solid
        blue
        type="button"
        :label="
          $t(
            showLogin
              ? 'INBOX_MGMT.ADD.TIKTOK_LITE.SETTINGS.CLOSE_BUTTON'
              : 'INBOX_MGMT.ADD.TIKTOK_LITE.SETTINGS.OPEN_QR_BUTTON'
          )
        "
        @click="showLogin = !showLogin"
      />
      <NextButton
        slate
        outline
        type="button"
        :is-loading="isOpeningBridgePage"
        :label="
          $t('INBOX_MGMT.ADD.TIKTOK_LITE.SETTINGS.OPEN_BRIDGE_PAGE_BUTTON')
        "
        @click="openBridgePage()"
      />
    </div>

    <TiktokLiteLogin v-if="showLogin" :inbox-id="inbox.id" />
  </div>
</template>
