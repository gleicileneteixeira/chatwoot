<script setup>
import { computed, useAttrs } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { resolveBrandLogo } from 'dashboard/helper/themeHelper';

const attrs = useAttrs();
const globalConfig = useMapGetter('globalConfig/get');
const { uiSettings } = useUISettings();

// The chosen mode is a color + logo package: Chatwoot shows its own
// logo, ATTO CRM/Glow/Custom show the installation logo.
const logoSource = computed(() =>
  resolveBrandLogo(uiSettings.value, globalConfig.value, 'logoThumbnail')
);
</script>

<template>
  <img v-bind="attrs" :src="logoSource" />
</template>
