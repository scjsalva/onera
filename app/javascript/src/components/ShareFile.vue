<script setup>
import { onMounted, ref } from 'vue';
import AppIcon from './AppIcon.vue';

// Sends a file through the phone's share sheet (Messages, Messenger, mail...).
// Only shown where the browser can share files; elsewhere the download link
// next to it does the job.
const props = defineProps({
  url: { type: String, required: true },
  filename: { type: String, required: true },
  title: { type: String, default: '' },
});

const supported = ref(false);
const busy = ref(false);
const failed = ref(false);

onMounted(() => {
  const probe = new File([''], 'probe.pdf', { type: 'application/pdf' });
  supported.value = Boolean(navigator.canShare?.({ files: [probe] }));
});

async function share() {
  busy.value = true;
  failed.value = false;
  try {
    const response = await fetch(props.url, { credentials: 'same-origin' });
    if (!response.ok) throw new Error(String(response.status));
    const file = new File([await response.blob()], props.filename, { type: 'application/pdf' });
    await navigator.share({ files: [file], title: props.title });
  } catch (error) {
    if (error?.name !== 'AbortError') failed.value = true;
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <button v-if="supported" type="button" class="btn-primary flex-1" :disabled="busy" @click="share">
    <AppIcon name="share" />{{ busy ? 'Preparing…' : 'Share' }}
  </button>
  <p v-if="failed" class="basis-full text-xs text-negative-600">Couldn't share it. Download it instead.</p>
</template>
