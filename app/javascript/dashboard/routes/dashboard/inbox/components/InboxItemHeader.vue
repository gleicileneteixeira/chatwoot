<script setup>
import { ref, onMounted, onUnmounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { getUnixTime } from 'date-fns';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert, useTrack } from 'dashboard/composables';
import { CMD_SNOOZE_NOTIFICATION } from 'dashboard/helper/commandbar/events';
import wootConstants from 'dashboard/constants/globals';
import { findSnoozeTime } from 'dashboard/helper/snoozeHelpers';
import { INBOX_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import { emitter } from 'shared/helpers/mitt';
import PaginationButton from './PaginationButton.vue';
import CustomSnoozeModal from 'dashboard/components/CustomSnoozeModal.vue';
import BackButton from 'dashboard/components/widgets/BackButton.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  totalLength: {
    type: Number,
    default: 0,
  },
  currentIndex: {
    type: Number,
    default: 0,
  },
  activeNotification: {
    type: Object,
    default: null,
  },
});

const emit = defineEmits(['next', 'prev']);

const { t } = useI18n();
const router = useRouter();
const store = useStore();
const meta = useMapGetter('notifications/getMeta');

const showCustomSnoozeModal = ref(false);

const openSnoozeNotificationModal = () => {
  const ninja = document.querySelector('ninja-keys');
  ninja.open({ parent: 'snooze_notification' });
};

const hideCustomSnoozeModal = () => {
  showCustomSnoozeModal.value = false;
};

const snoozeNotification = async snoozedUntil => {
  try {
    await store.dispatch('notifications/snooze', {
      id: props.activeNotification?.id,
      snoozedUntil,
    });

    useAlert(t('INBOX.ALERTS.SNOOZE'));
  } catch (error) {
    // Silently fail without any change in the UI
  }
};

const onCmdSnoozeNotification = snoozeType => {
  if (snoozeType === wootConstants.SNOOZE_OPTIONS.UNTIL_CUSTOM_TIME) {
    showCustomSnoozeModal.value = true;
  } else if (typeof snoozeType === 'number') {
    snoozeNotification(snoozeType);
  } else {
    const snoozedUntil = findSnoozeTime(snoozeType) || null;
    snoozeNotification(snoozedUntil);
  }
};

const scheduleCustomSnooze = customSnoozeTime => {
  showCustomSnoozeModal.value = false;
  if (customSnoozeTime) {
    const snoozedUntil = getUnixTime(customSnoozeTime) || null;
    snoozeNotification(snoozedUntil);
  }
};

const deleteNotification = () => {
  useTrack(INBOX_EVENTS.DELETE_NOTIFICATION);
  store
    .dispatch('notifications/delete', {
      notification: props.activeNotification,
      unread_count: meta.value.unreadCount,
      count: meta.value.count,
    })
    .then(() => {
      useAlert(t('INBOX.ALERTS.DELETE'));
    });
  router.replace({ name: 'inbox_view' });
};

onMounted(() => {
  emitter.on(CMD_SNOOZE_NOTIFICATION, onCmdSnoozeNotification);
});

onUnmounted(() => {
  emitter.off(CMD_SNOOZE_NOTIFICATION, onCmdSnoozeNotification);
});
</script>

<template>
  <div class="flex shrink-0 items-center gap-1">
    <BackButton
      compact
      mobile-icon-only
      :button-label="t('INBOX.ACTION_HEADER.BACK')"
      class="flex xl:hidden"
    />
    <PaginationButton
      v-if="totalLength > 1"
      :total-length="totalLength"
      :current-index="currentIndex + 1"
      @next="emit('next')"
      @prev="emit('prev')"
    />
    <span
      v-if="totalLength > 1"
      class="mx-1 h-5 w-px shrink-0 bg-n-weak"
      aria-hidden="true"
    />
    <NextButton
      v-tooltip.bottom="t('INBOX.ACTION_HEADER.SNOOZE')"
      :aria-label="t('INBOX.ACTION_HEADER.SNOOZE')"
      icon="i-lucide-bell-minus"
      slate
      sm
      faded
      @click="openSnoozeNotificationModal"
    />
    <NextButton
      v-tooltip.bottom="t('INBOX.ACTION_HEADER.DELETE')"
      :aria-label="t('INBOX.ACTION_HEADER.DELETE')"
      icon="i-lucide-trash-2"
      slate
      sm
      faded
      @click="deleteNotification"
    />
    <woot-modal
      v-model:show="showCustomSnoozeModal"
      :on-close="hideCustomSnoozeModal"
    >
      <CustomSnoozeModal
        @close="hideCustomSnoozeModal"
        @choose-time="scheduleCustomSnooze"
      />
    </woot-modal>
  </div>
</template>
