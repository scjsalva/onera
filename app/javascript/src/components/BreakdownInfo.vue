<script setup>
import { ref } from 'vue';
import AppIcon from './AppIcon.vue';
import BreakdownSheet from './BreakdownSheet.vue';

// A small (i) beside a figure that opens how it was worked out.
const props = defineProps({
  breakdown: { type: [Object, String], required: true },
  label: { type: String, default: 'How this was worked out' },
  tone: { type: String, default: 'plain' },
});

const data = typeof props.breakdown === 'string' ? JSON.parse(props.breakdown) : props.breakdown;
const open = ref(false);
</script>

<template>
  <button
    type="button"
    class="press -m-1.5 inline-flex shrink-0 items-center justify-center rounded-full p-1.5 align-middle"
    :class="tone === 'light' ? 'text-white/70 hover:text-white' : 'text-ink-400 hover:text-ink-700'"
    :aria-label="label"
    @click="open = true"
  >
    <AppIcon name="info" size="icon-sm" />
  </button>
  <BreakdownSheet v-bind="data" :open="open" @close="open = false" />
</template>
