<script setup>
import { ref, watch } from 'vue';
import http from '@/lib/http';
import BottomSheet from './BottomSheet.vue';
import AppIcon from './AppIcon.vue';

// How a figure was worked out, the same way everywhere: the lines that make
// it up, grouped into sections, then the total it comes to.
//   sections: [{ heading, lines: [{ label, sub, amount, estimated }], subtotal }]
//   total: { label, amount }
const props = defineProps({
  open: { type: Boolean, default: false },
  title: { type: String, default: '' },
  subtitle: { type: String, default: '' },
  sections: { type: Array, default: () => [] },
  total: { type: Object, default: null },
  notes: { type: Array, default: () => [] },
  link: { type: Object, default: null },
  // { url, label }: asks the other person to pay up.
  remind: { type: Object, default: null },
  loading: { type: Boolean, default: false },
  error: { type: String, default: '' },
});
defineEmits(['close']);

const reminded = ref('');
const sending = ref(false);
watch(() => props.open, () => (reminded.value = ''));

async function sendReminder() {
  sending.value = true;
  try {
    const { data } = await http.post(props.remind.url);
    reminded.value = data.message;
  } catch (error) {
    reminded.value = error.response?.data?.message || "Couldn't send the reminder. Try again.";
  } finally {
    sending.value = false;
  }
}
</script>

<template>
  <BottomSheet :open="open" :title="title" :subtitle="subtitle" @close="$emit('close')">
    <p v-if="loading" class="py-6 text-center text-sm text-ink-500">Working it out…</p>
    <p v-else-if="error" class="py-6 text-center text-sm text-negative-600">{{ error }}</p>
    <div v-else class="text-sm">
      <section v-for="(section, index) in sections" :key="index" class="border-b border-dashed border-ink-200 py-3 first:pt-0">
        <h3 v-if="section.heading" class="mb-1.5 text-xs font-semibold uppercase tracking-wide text-ink-500">{{ section.heading }}</h3>
        <ul class="space-y-1.5">
          <li v-for="(line, i) in section.lines" :key="i" class="flex items-baseline gap-3">
            <span class="min-w-0 flex-1">
              <span class="block truncate text-ink-900">{{ line.label }}</span>
              <span v-if="line.sub" class="block truncate text-xs text-ink-500">{{ line.sub }}</span>
            </span>
            <span class="tnum shrink-0 text-ink-900">
              {{ line.amount }}<span v-if="line.estimated" class="text-xs text-sand-600"> est.</span>
            </span>
          </li>
        </ul>
        <p v-if="section.subtotal" class="mt-1.5 flex justify-between text-xs text-ink-500">
          <span>{{ section.subtotalLabel || 'Subtotal' }}</span><span class="tnum">{{ section.subtotal }}</span>
        </p>
      </section>
      <p v-if="total" class="flex items-baseline justify-between border-t-2 border-ink-900 pt-3 font-semibold text-ink-900">
        <span>{{ total.label }}</span><span class="tnum text-base">{{ total.amount }}</span>
      </p>
      <p v-for="(note, i) in notes" :key="`n${i}`" class="mt-2 text-xs text-ink-500">{{ note }}</p>
    </div>

    <template v-if="link || remind" #footer>
      <p v-if="reminded" class="mb-2 text-center text-sm text-ink-600" role="status">{{ reminded }}</p>
      <div class="sheet-actions">
        <button v-if="remind && !reminded" type="button" class="sheet-action" :disabled="sending" @click="sendReminder">
          <AppIcon name="bell" />{{ remind.label }}
        </button>
        <a v-if="link" :href="link.href" class="sheet-action sheet-action-primary"><AppIcon :name="link.icon || 'receipt'" />{{ link.label }}</a>
      </div>
    </template>
  </BottomSheet>
</template>
