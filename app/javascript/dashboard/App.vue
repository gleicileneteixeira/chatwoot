<script>
import { mapGetters } from 'vuex';
import LoadingState from './components/widgets/LoadingState.vue';
import NetworkNotification from './components/NetworkNotification.vue';
import UpdateBanner from './components/app/UpdateBanner.vue';
import StatusBanner from './components/app/StatusBanner.vue';
import PaymentPendingBanner from './components/app/PaymentPendingBanner.vue';
import PendingEmailVerificationBanner from './components/app/PendingEmailVerificationBanner.vue';
import vueActionCable from './helper/actionCable';
import { useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import WootSnackbarBox from './components/SnackbarContainer.vue';
import { setColorTheme } from './helper/themeHelper';
import { isOnOnboardingView } from 'v3/helpers/RouteHelper';
import { useAccount } from 'dashboard/composables/useAccount';
import { useFontSize } from 'dashboard/composables/useFontSize';
import {
  registerSubscription,
  verifyServiceWorkerExistence,
} from './helper/pushHelper';
import ReconnectService from 'dashboard/helper/ReconnectService';
import { updateNotificationBadges } from './helper/AudioAlerts/faviconHelper';
import { useUISettings } from 'dashboard/composables/useUISettings';
import NativeShareInbox from '../native/components/NativeShareInbox.vue';
import NativePushPrompt from '../native/components/NativePushPrompt.vue';
import PushNotificationBanner from './components/PushNotificationBanner.vue';
import NotificationQuickReply from './components/NotificationQuickReply.vue';

export default {
  name: 'App',

  components: {
    LoadingState,
    NetworkNotification,
    UpdateBanner,
    StatusBanner,
    PaymentPendingBanner,
    WootSnackbarBox,
    PendingEmailVerificationBanner,
    NativeShareInbox,
    NativePushPrompt,
    PushNotificationBanner,
    NotificationQuickReply,
  },
  setup() {
    const router = useRouter();
    const store = useStore();
    const { accountId } = useAccount();
    // Use the font size composable (it automatically sets up the watcher)
    const { currentFontSize } = useFontSize();
    const { uiSettings } = useUISettings();

    return {
      router,
      store,
      currentAccountId: accountId,
      currentFontSize,
      uiSettings,
    };
  },
  data() {
    return {
      latestChatwootVersion: null,
      actionCable: null,
      reconnectService: null,
    };
  },
  computed: {
    ...mapGetters({
      getAccount: 'accounts/getAccount',
      isRTL: 'accounts/isRTL',
      currentUser: 'getCurrentUser',
      authUIFlags: 'getAuthUIFlags',
      badgeUnreadCount: 'conversationUnreadCounts/getBadgeUnreadCount',
      systemUnreadCount: 'notifications/getSystemUnreadCount',
    }),
    hideOnOnboardingView() {
      return !isOnOnboardingView(this.$route);
    },
    isNativeApp() {
      return Boolean(window.chatwootConfig?.isNativeApp);
    },
  },

  watch: {
    // Bolinha com número no favicon e no ícone do atalho/PWA, seguindo a
    // contagem de conversas abertas não lidas da barra lateral (não o
    // sino de notificações). Null = ainda não carregou: não mexe na
    // bolinha, abrir o atalho não zera; abrir a conversa é que baixa.
    badgeUnreadCount: {
      immediate: true,
      handler() {
        this.updateFaviconBadge();
      },
    },
    // Aviso do sistema não lido (caixa/agendamento) também entra na
    // bolinha do favicon, somado às conversas não lidas.
    systemUnreadCount() {
      this.updateFaviconBadge();
    },
    uiSettings: {
      deep: true,
      immediate: true,
      handler(settings) {
        this.initializeColorTheme(settings);
      },
    },
    currentAccountId: {
      immediate: true,
      handler(accountId) {
        if (accountId) {
          this.initializeAccount(accountId);
        }
      },
    },
  },
  mounted() {
    this.listenToThemeChanges();
    // If user locale is set, use it; otherwise use account locale
    this.setLocale(
      this.uiSettings?.locale || window.chatwootConfig.selectedLocale
    );
  },
  unmounted() {
    if (this.actionCable) {
      this.actionCable.disconnect();
    }
    if (this.reconnectService) {
      this.reconnectService.disconnect();
    }
  },
  methods: {
    updateFaviconBadge() {
      if (this.badgeUnreadCount === null || this.badgeUnreadCount === undefined) return;
      updateNotificationBadges(this.badgeUnreadCount + (this.systemUnreadCount || 0));
    },
    initializeColorTheme(settings = this.uiSettings) {
      setColorTheme(
        window.matchMedia('(prefers-color-scheme: dark)').matches,
        settings
      );
    },
    listenToThemeChanges() {
      const mql = window.matchMedia('(prefers-color-scheme: dark)');
      mql.onchange = e => setColorTheme(e.matches, this.uiSettings);
    },
    setLocale(locale) {
      if (locale) {
        this.$root.$i18n.locale = locale;
      }
    },
    async initializeAccount(accountId) {
      await this.$store.dispatch('accounts/get');

      if (accountId !== this.currentAccountId) {
        return;
      }

      this.$store.dispatch('setActiveAccount', {
        accountId,
      });
      const account = this.getAccount(accountId);
      const { locale, latest_chatwoot_version: latestChatwootVersion } =
        account;
      const { pubsub_token: pubsubToken } = this.currentUser || {};
      // If user locale is set, use it; otherwise use account locale
      this.setLocale(this.uiSettings?.locale || locale);
      this.latestChatwootVersion = latestChatwootVersion;
      if (this.actionCable) {
        this.actionCable.disconnect();
      }
      this.actionCable = vueActionCable.init(this.store, pubsubToken);
      if (this.reconnectService) {
        this.reconnectService.disconnect();
      }
      this.reconnectService = new ReconnectService(this.store, this.router);
      window.reconnectService = this.reconnectService;

      verifyServiceWorkerExistence(registration =>
        registration.pushManager.getSubscription().then(subscription => {
          if (subscription) {
            registerSubscription();
          }
        })
      );
    },
  },
};
</script>

<template>
  <div
    v-if="!authUIFlags.isFetching"
    id="app"
    class="flex flex-col w-full h-dvh min-h-0 bg-n-background"
    :class="{ 'native-safe-area': isNativeApp }"
    :dir="isRTL ? 'rtl' : 'ltr'"
  >
    <UpdateBanner :latest-chatwoot-version="latestChatwootVersion" />
    <StatusBanner />
    <template v-if="currentAccountId">
      <!-- Convite para ativar a janelinha de notificação do navegador em
           todas as telas (antes só na lista de Conversas: quem vive no
           Leads/Kanban nunca via e a permissão nunca era pedida). -->
      <PushNotificationBanner
        v-if="!isNativeApp"
        :account-id="currentAccountId"
      />
      <PendingEmailVerificationBanner v-if="hideOnOnboardingView" />
      <PaymentPendingBanner v-if="hideOnOnboardingView" />
    </template>
    <router-view v-slot="{ Component }">
      <transition name="fade" mode="out-in">
        <component :is="Component" />
      </transition>
    </router-view>
    <WootSnackbarBox />
    <NotificationQuickReply v-if="!isNativeApp" />
    <NetworkNotification />
    <NativeShareInbox v-if="isNativeApp" />
    <NativePushPrompt v-if="isNativeApp" />
  </div>
  <LoadingState v-else />
</template>

<style lang="scss">
@import './assets/scss/app';

.v-popper--theme-tooltip .v-popper__inner {
  background: black !important;
  font-size: 0.75rem;
  padding: 4px 8px !important;
  border-radius: 6px;
  font-weight: 400;
}

.v-popper--theme-tooltip .v-popper__arrow-container {
  display: none;
}

.native-safe-area {
  padding-top: env(safe-area-inset-top);
  padding-right: env(safe-area-inset-right);
  padding-bottom: env(safe-area-inset-bottom);
  padding-left: env(safe-area-inset-left);
}
</style>
