<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';

// Avisos de lead/negócio parado: mesma seção nas configurações do
// Kanban e nos Leads. Padrões razoáveis: lead 24h sem mensagem,
// negócio 3 dias sem movimentação; no máximo 1 aviso por dia de cada.
const { t } = useI18n();
const { currentAccount, updateAccount } = useAccount();

const saved = currentAccount.value?.settings?.stale_alerts || {};
const leadEnabled = ref(saved.lead_enabled !== false);
const leadHours = ref(saved.lead_hours || 24);
const dealEnabled = ref(saved.deal_enabled !== false);
const dealDays = ref(saved.deal_days || 3);
const isSaving = ref(false);

const save = async () => {
  isSaving.value = true;
  try {
    await updateAccount({
      stale_alerts: {
        lead_enabled: leadEnabled.value,
        lead_hours: Math.min(720, Math.max(1, Number(leadHours.value) || 24)),
        deal_enabled: dealEnabled.value,
        deal_days: Math.min(90, Math.max(1, Number(dealDays.value) || 3)),
      },
    });
    useAlert(t('KANBAN.STALE_SAVED'));
  } catch (error) {
    useAlert(t('KANBAN.API.ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <section class="flex flex-col gap-3">
    <h3 class="text-sm font-semibold text-slate-800 dark:text-slate-100">
      {{ t('KANBAN.STALE_ALERTS') }}
    </h3>
    <p class="text-xs text-slate-500 dark:text-slate-400">
      {{ t('KANBAN.STALE_ALERTS_HELP') }}
    </p>
    <div class="flex flex-wrap items-center gap-2 text-sm text-slate-700 dark:text-slate-200">
      <label class="flex cursor-pointer items-center gap-2">
        <input v-model="leadEnabled" type="checkbox" class="size-4 accent-woot-500" />
        {{ t('KANBAN.STALE_LEAD') }}
      </label>
      <span>{{ t('KANBAN.STALE_LEAD_AFTER') }}</span>
      <input
        v-model.number="leadHours"
        type="number"
        min="1"
        max="720"
        :disabled="!leadEnabled"
        class="w-20 rounded-lg border border-slate-300 bg-white px-2 py-1.5 text-sm disabled:opacity-50 dark:border-slate-600 dark:bg-slate-800"
      />
      <span>{{ t('KANBAN.STALE_HOURS') }}</span>
    </div>
    <div class="flex flex-wrap items-center gap-2 text-sm text-slate-700 dark:text-slate-200">
      <label class="flex cursor-pointer items-center gap-2">
        <input v-model="dealEnabled" type="checkbox" class="size-4 accent-woot-500" />
        {{ t('KANBAN.STALE_DEAL') }}
      </label>
      <span>{{ t('KANBAN.STALE_DEAL_AFTER') }}</span>
      <input
        v-model.number="dealDays"
        type="number"
        min="1"
        max="90"
        :disabled="!dealEnabled"
        class="w-20 rounded-lg border border-slate-300 bg-white px-2 py-1.5 text-sm disabled:opacity-50 dark:border-slate-600 dark:bg-slate-800"
      />
      <span>{{ t('KANBAN.STALE_DAYS') }}</span>
    </div>
    <div>
      <button
        type="button"
        :disabled="isSaving"
        class="rounded-lg bg-woot-500 px-3 py-2 text-sm font-medium text-white hover:bg-woot-600 disabled:opacity-50"
        @click="save"
      >
        {{ t('KANBAN.SAVE') }}
      </button>
    </div>
  </section>
</template>
