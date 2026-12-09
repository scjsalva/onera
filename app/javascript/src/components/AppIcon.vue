<script setup>
import icons from '@/lib/icons.json';

defineProps({
  name: { type: String, required: true },
  size: { type: String, default: 'icon-md' },
});
</script>

<template>
  <svg :class="size" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24" aria-hidden="true">
    <path :d="icons[name]" stroke-linecap="round" stroke-linejoin="round" />
  </svg>
</template>
