<script setup>
import { computed, ref } from 'vue';
import AppIcon from './AppIcon.vue';
import BottomSheet from './BottomSheet.vue';
import { evaluate, toField } from '@/lib/calc';

// A small button beside a money field that opens a calculator in its own
// sheet, over whatever is open, and puts the answer back in the field.
// Inside Vue it works through v-model; in a server-rendered form, `for` names
// the input's id.
const props = defineProps({
  modelValue: { type: [String, Number], default: null },
  for: { type: String, default: null },
  places: { type: [Number, String], default: 2 },
});
const emit = defineEmits(['update:modelValue']);

const open = ref(false);
const expression = ref('');

const field = () => (props.for ? document.getElementById(props.for) : null);
const result = computed(() => evaluate(expression.value));
const answer = computed(() => (result.value === null ? null : toField(result.value, Number(props.places))));

function start() {
  const current = props.for ? field()?.value : props.modelValue;
  expression.value = current === null || current === undefined ? '' : String(current).replace(/,/g, '');
  open.value = true;
}

const keys = ['C', '(', ')', '÷', '7', '8', '9', '×', '4', '5', '6', '−', '1', '2', '3', '+', '0', '.', '⌫', '='];
const operators = ['÷', '×', '−', '+'];

function press(key) {
  if (key === 'C') expression.value = '';
  else if (key === '⌫') expression.value = expression.value.slice(0, -1);
  else if (key === '=') { if (answer.value !== null) expression.value = answer.value; }
  else expression.value += key;
}

function use() {
  if (answer.value === null) return;

  if (props.for) {
    const input = field();
    if (input) {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, answer.value);
      input.dispatchEvent(new Event('input', { bubbles: true }));
      input.dispatchEvent(new Event('change', { bubbles: true }));
    }
  } else {
    emit('update:modelValue', answer.value);
  }
  open.value = false;
}
</script>

<template>
  <span class="inline-flex shrink-0">
    <button
      type="button"
      class="press grid h-9 w-9 shrink-0 place-items-center rounded-xl text-ink-500 transition hover:bg-ink-100 hover:text-ink-700"
      aria-label="Open calculator"
      @click="start"
    >
      <svg class="icon-md" fill="none" stroke="currentColor" stroke-width="1.9" viewBox="0 0 24 24">
        <rect x="5" y="3" width="14" height="18" rx="2.5" />
        <path stroke-linecap="round" d="M8.5 7.5h7M8.5 12h.01M12 12h.01M15.5 12h.01M8.5 15.5h.01M12 15.5h.01M15.5 15.5h.01M8.5 18h.01M12 18h.01M15.5 18h.01" />
      </svg>
    </button>

    <BottomSheet :open="open" title="Calculator" max-width="max-w-sm" @close="open = false">
      <div class="rounded-2xl bg-ink-50 px-4 py-3 text-right">
        <p class="min-h-[1.25rem] break-all text-sm text-ink-500">{{ expression || '0' }}</p>
        <p class="tnum truncate text-3xl font-bold text-ink-900">{{ answer ?? '—' }}</p>
      </div>
      <div class="mt-3 grid grid-cols-4 gap-2">
        <button
          v-for="key in keys"
          :key="key"
          type="button"
          :aria-label="key === '⌫' ? 'Delete' : key"
          :class="[
            'press h-12 rounded-xl text-lg font-semibold transition',
            key === '=' ? 'bg-brand-600 text-white' :
            operators.includes(key) || ['C', '(', ')', '⌫'].includes(key) ? 'bg-ink-100 text-brand-700' : 'bg-ink-50 text-ink-900',
          ]"
          @click="press(key)"
        >
          {{ key }}
        </button>
      </div>

      <template #footer>
        <div class="sheet-actions">
          <button type="button" class="sheet-action sheet-action-quiet" @click="open = false"><AppIcon name="x" />Cancel</button>
          <button type="button" class="sheet-action sheet-action-primary" :disabled="answer === null" @click="use">
            <AppIcon name="check" />
            Use {{ answer ?? '' }}
          </button>
        </div>
      </template>
    </BottomSheet>
  </span>
</template>
