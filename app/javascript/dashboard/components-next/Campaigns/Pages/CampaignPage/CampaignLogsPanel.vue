<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import CampaignsAPI from 'dashboard/api/campaigns';
import Button from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  campaign: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['close']);

const { t } = useI18n();
const store = useStore();

const logs = ref([]);
const counts = ref({});
const total = ref(0);
const page = ref(1);
const statusFilter = ref('');
const isLoading = ref(false);
const isActing = ref(false);
const status = ref(props.campaign.campaign_status);

const STATUSES = ['', 'pending', 'sent', 'failed', 'skipped'];

const countsText = computed(() =>
  t('CAMPAIGN.LOGS.COUNTS', {
    SENT: counts.value.sent || 0,
    PENDING: counts.value.pending || 0,
    FAILED: counts.value.failed || 0,
    SKIPPED: counts.value.skipped || 0,
  })
);

const hasMore = computed(() => logs.value.length < total.value);
const canPause = computed(() => ['active', 'processing'].includes(status.value));
const canResume = computed(() => status.value === 'paused');
const canCancel = computed(() =>
  ['active', 'processing', 'paused'].includes(status.value)
);

const fetchLogs = async (reset = true) => {
  isLoading.value = true;
  try {
    if (reset) page.value = 1;
    const { data } = await CampaignsAPI.logs(props.campaign.id, {
      status: statusFilter.value || undefined,
      page: page.value,
    });
    counts.value = data.counts || {};
    total.value = data.total || 0;
    logs.value = reset ? data.logs : [...logs.value, ...data.logs];
  } catch (error) {
    useAlert(t('CAMPAIGN.LOGS.ACTION_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const loadMore = () => {
  page.value += 1;
  fetchLogs(false);
};

const setFilter = value => {
  statusFilter.value = value;
  fetchLogs();
};

const runAction = async action => {
  isActing.value = true;
  try {
    await store.dispatch(`campaigns/${action}`, props.campaign.id);
    const updated = store.getters['campaigns/getAllCampaigns'].find(
      c => c.id === props.campaign.id
    );
    status.value = updated?.campaign_status || status.value;
    await fetchLogs();
  } catch (error) {
    useAlert(t('CAMPAIGN.LOGS.ACTION_ERROR'));
  } finally {
    isActing.value = false;
  }
};

const reasonText = log => {
  if (!log.reason) return '';
  const key = `CAMPAIGN.LOGS.REASONS.${log.reason}`;
  const translated = t(key);
  return translated === key ? log.reason : translated;
};

const formatTime = value =>
  value ? new Date(value).toLocaleString() : '';

onMounted(() => fetchLogs());
</script>

<template>
  <div
    class="fixed inset-0 z-50 flex items-start justify-center overflow-y-auto bg-n-alpha-black2 p-2 sm:p-6"
    @click.self="emit('close')"
  >
    <div
      class="w-full max-w-lg rounded-xl border border-n-weak bg-n-solid-1 shadow-md"
    >
      <div class="flex flex-col gap-3 p-4 sm:p-6">
        <div class="flex items-center justify-between gap-2">
          <h3 class="min-w-0 truncate text-base font-medium text-n-slate-12">
            {{ t('CAMPAIGN.LOGS.TITLE') }} · {{ campaign.title }}
          </h3>
          <Button
            variant="faded"
            color="slate"
            size="sm"
            icon="i-lucide-x"
            @click="emit('close')"
          />
        </div>

        <p class="text-xs text-n-slate-11">{{ countsText }}</p>

        <div class="flex flex-wrap gap-2">
          <Button
            v-if="canPause"
            variant="faded"
            color="slate"
            size="sm"
            :label="t('CAMPAIGN.LOGS.PAUSE')"
            :disabled="isActing"
            @click="runAction('pause')"
          />
          <Button
            v-if="canResume"
            size="sm"
            :label="t('CAMPAIGN.LOGS.RESUME')"
            :disabled="isActing"
            @click="runAction('resume')"
          />
          <Button
            v-if="canCancel"
            variant="faded"
            color="ruby"
            size="sm"
            :label="t('CAMPAIGN.LOGS.CANCEL')"
            :disabled="isActing"
            @click="runAction('cancel')"
          />
          <Button
            variant="faded"
            color="slate"
            size="sm"
            icon="i-lucide-refresh-cw"
            :disabled="isLoading"
            @click="fetchLogs()"
          />
        </div>

        <div class="flex flex-wrap gap-1">
          <Button
            v-for="value in STATUSES"
            :key="value || 'all'"
            type="button"
            size="sm"
            :variant="statusFilter === value ? 'solid' : 'faded'"
            color="slate"
            :label="
              value
                ? t(`CAMPAIGN.LOGS.STATUS.${value}`)
                : t('CAMPAIGN.LOGS.ALL')
            "
            @click="setFilter(value)"
          />
        </div>

        <p v-if="isLoading && !logs.length" class="text-sm text-n-slate-11">
          {{ t('CAMPAIGN.LOGS.LOADING') }}
        </p>
        <p v-else-if="!logs.length" class="text-sm text-n-slate-11">
          {{ t('CAMPAIGN.LOGS.EMPTY') }}
        </p>
        <ul v-else class="flex max-h-[50vh] flex-col gap-2 overflow-y-auto">
          <li
            v-for="log in logs"
            :key="log.id"
            class="rounded-lg border border-n-weak p-2 text-xs"
          >
            <div class="flex flex-wrap items-center justify-between gap-2">
              <span class="min-w-0 break-words font-medium text-n-slate-12">
                {{ log.name || log.phone_number }}
                <span v-if="log.name" class="text-n-slate-11">
                  {{ log.phone_number }}
                </span>
              </span>
              <span class="rounded-md bg-n-alpha-2 px-2 py-0.5 text-n-slate-12">
                {{ t(`CAMPAIGN.LOGS.STATUS.${log.status}`) }}
              </span>
            </div>
            <p v-if="log.sent_at" class="mt-1 text-n-slate-11">
              {{ formatTime(log.sent_at) }}
            </p>
            <p v-if="reasonText(log)" class="mt-1 break-words text-n-ruby-11">
              {{ reasonText(log) }}
            </p>
          </li>
        </ul>

        <Button
          v-if="hasMore"
          variant="faded"
          color="slate"
          size="sm"
          :label="t('CAMPAIGN.LOGS.LOAD_MORE')"
          :disabled="isLoading"
          @click="loadMore"
        />
      </div>
    </div>
  </div>
</template>
