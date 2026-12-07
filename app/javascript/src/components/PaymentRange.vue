<script setup>
import { ref } from 'vue';
import http from '@/lib/http';

// The dates a payment is for, both inclusive. Once both are set, the server
// works out what is owed for expenses in that range, net of payments already
// made for it, and fills the amount in. The amount stays editable.
const props = defineProps({
  groupId: { type: [Number, String], default: null },
  settlementId: { type: [Number, String], default: null },
  from: { type: String, default: '' },
  to: { type: String, default: '' },
});

const coversFrom = ref(props.from);
const coversTo = ref(props.to);
const note = ref('');
const root = ref(null);

const field = (name) => root.value?.closest('form')?.querySelector(`[name="settlement[${name}]"]`);

async function workOut() {
  note.value = '';
  if (!coversFrom.value || !coversTo.value) return;
  if (coversTo.value < coversFrom.value) {
    note.value = 'The dates end before they start.';
    return;
  }

  try {
    const { data } = await http.get('/api/range_dues', {
      params: {
        group_id: props.groupId || undefined,
        except_id: props.settlementId || undefined,
        payer_id: field('payer_id')?.value,
        recipient_id: field('recipient_id')?.value,
        currency_code: field('currency_code')?.value,
        covers_from: coversFrom.value,
        covers_to: coversTo.value,
      },
    });
    const amount = field('amount');
    if (amount && data.amount.minor > 0) amount.value = data.amount.input;
    note.value = data.amount.minor > 0
      ? `${data.amount.formatted} owed for these dates, after payments already made for them.`
      : 'Nothing owed for these dates in this currency.';
  } catch {
    note.value = 'Could not work it out just now. Choose who paid whom first.';
  }
}

function clear() {
  coversFrom.value = '';
  coversTo.value = '';
  note.value = '';
}
</script>

<template>
  <div ref="root">
    <label class="label">For expenses dated (optional)</label>
    <div class="grid grid-cols-2 gap-3">
      <input v-model="coversFrom" type="date" name="settlement[covers_from]" aria-label="From" class="input" @change="workOut" />
      <input v-model="coversTo" type="date" name="settlement[covers_to]" aria-label="To" class="input" @change="workOut" />
    </div>
    <p class="mt-1 text-xs text-ink-500">
      <template v-if="note">{{ note }} </template>
      <template v-else>Both dates count. Leave empty to pay towards the whole balance.</template>
      <button v-if="coversFrom || coversTo" type="button" class="font-semibold text-brand-600" @click="clear">Clear</button>
    </p>
  </div>
</template>
