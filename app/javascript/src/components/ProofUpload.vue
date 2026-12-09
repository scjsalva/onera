<script setup>
import { ref } from 'vue';
import AppIcon from './AppIcon.vue';

// Adds a picture of a payment made outside the app. The picture is shrunk to
// at most 1600px on its longest side and re-encoded as JPEG here, before it
// is sent, so what is stored is a few hundred kilobytes rather than a
// multi-megabyte phone photo.
const props = defineProps({
  action: { type: String, required: true },
  settlementId: { type: [Number, String], required: true },
});

const MAX_SIDE = 1600;
const busy = ref(false);
const error = ref('');
const input = ref(null);
const token = document.querySelector('meta[name="csrf-token"]')?.content;

async function shrink(file) {
  const bitmap = await createImageBitmap(file);
  const scale = Math.min(1, MAX_SIDE / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(bitmap.width * scale);
  canvas.height = Math.round(bitmap.height * scale);
  const ctx = canvas.getContext('2d');
  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  return new Promise((resolve) => canvas.toBlob(resolve, 'image/jpeg', 0.8));
}

async function upload(event) {
  const file = event.target.files?.[0];
  if (!file) return;
  error.value = '';
  busy.value = true;

  try {
    const blob = await shrink(file);
    const body = new FormData();
    body.append('authenticity_token', token);
    body.append('settlement_id', props.settlementId);
    body.append('file', blob, file.name.replace(/\.[^.]+$/, '') + '.jpg');

    const response = await fetch(props.action, { method: 'POST', body, headers: { Accept: 'application/json' } });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error);
    window.Turbo ? window.Turbo.visit(data.url, { action: 'replace' }) : (window.location = data.url);
  } catch (failure) {
    error.value = failure.message || 'That picture could not be added. Try a screenshot or a JPEG.';
    busy.value = false;
  } finally {
    if (input.value) input.value.value = '';
  }
}
</script>

<template>
  <div class="mt-2">
    <label class="btn-secondary w-full cursor-pointer" :class="{ 'opacity-60': busy }">
      <input ref="input" type="file" accept="image/*" class="sr-only" :disabled="busy" @change="upload" />
      <AppIcon name="camera" />
      {{ busy ? 'Adding…' : 'Add a picture' }}
    </label>
    <p v-if="error" class="mt-1 text-xs text-negative-600">{{ error }}</p>
  </div>
</template>
