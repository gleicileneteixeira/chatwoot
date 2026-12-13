<script setup>
import { useRoute } from 'vue-router';

defineProps({
  keepAlive: {
    type: Boolean,
    default: true,
  },
});

const route = useRoute();
</script>

<template>
  <div
    class="flex flex-col w-full h-full m-0 overflow-auto bg-n-surface-1"
    :class="route.meta.wide ? 'pb-3 pt-2 px-3' : 'pb-8 pt-4 px-6'"
  >
    <div
      class="flex items-start w-full mx-auto"
      :class="route.meta.wide ? 'max-w-none' : 'max-w-5xl'"
    >
      <router-view v-slot="{ Component }">
        <keep-alive v-if="keepAlive">
          <component :is="Component" :key="route.fullPath" />
        </keep-alive>
        <component :is="Component" v-else :key="route.fullPath" />
      </router-view>
    </div>
  </div>
</template>
