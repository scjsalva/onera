<script setup>
import { computed, reactive, ref, watch } from 'vue';
import http from '@/lib/http';
import AppIcon from './AppIcon.vue';
import SegmentedControl from './SegmentedControl.vue';
import AvatarBubble from './AvatarBubble.vue';
import BottomSheet from './BottomSheet.vue';

// The settle-up decision, and the only place a conversion becomes binding.
//
// Two ways out of a group that has spent in more than one currency:
//   - "Each currency" pays every ledger in its own currency and converts
//     nothing at all;
//   - "One currency" picks a target, converts each expense once - at its own
//     rate if it was added with one, else the rate for its currency - and
//     collapses everything into one figure.
//
// Converting is optional and it is never done behind anyone's back.
const props = defineProps({
  group: { type: [Object, String], required: true },
  currencies: { type: [Array, String], default: () => [] },
  targetCurrency: { type: String, required: true },
  perCurrency: { type: [Array, String], default: () => [] },
  consolidated: { type: [Object, String], required: true },
  settlePath: { type: String, required: true },
  recordPath: { type: String, required: true },
  reloadPath: { type: String, required: true },
});

const parse = (value) => (typeof value === 'string' ? JSON.parse(value) : value);
const group = parse(props.group);
const currencyList = parse(props.currencies);
const buckets = parse(props.perCurrency);
const summary = ref(parse(props.consolidated));

const mode = ref(buckets.length > 1 ? 'each' : 'one');
const target = ref(props.targetCurrency);
const confirming = ref(false);

// Rates start at whatever the server suggested and are the user's to change.
const rates = reactive(Object.fromEntries(summary.value.lines.map((line) => [line.currency.code, line.rate])));

const modes = [
  { value: 'each', label: 'Each currency' },
  { value: 'one', label: 'One currency' },
];

const foreignLines = computed(() => summary.value.lines.filter((line) => line.currency.code !== target.value));
// Only currencies with expenses that came without a rate of their own need one.
const rateLines = computed(() => foreignLines.value.filter((line) => line.needs_rate));
const review = computed(() => summary.value.review || []);
const anyUnlocked = computed(() => review.value.length > 0);

// A brand new database has no rates in it at all, so a rate the server could
// not supply is the ordinary first case rather than an exotic one. Nothing is
// converted until every one of them has a number.
const rateFor = (code) => Number(String(rates[code] ?? '').trim());
const needsRate = computed(() =>
  rateLines.value.filter((line) => !(rateFor(line.currency.code) > 0))
);
const canLock = computed(() => anyUnlocked.value && needsRate.value.length === 0);

// A typed rate changes who pays what, so the payments are worked out again by
// the server - the same code that will write them - rather than guessed here.
let rateTimer;
watch(rates, () => {
  clearTimeout(rateTimer);
  if (needsRate.value.length) return;
  rateTimer = setTimeout(async () => {
    const params = { currency: target.value };
    rateLines.value.forEach((line) => {
      params[`rates[${line.currency.code}]`] = rates[line.currency.code];
    });
    try {
      const { data } = await http.get(`${props.reloadPath}.json`, { params });
      summary.value = data;
    } catch {
      // The figures stay as they were; locking recomputes them anyway.
    }
  }, 400);
});

// Which payment is open to show what it's made of.
const expanded = ref(null);
const toggle = (key) => (expanded.value = expanded.value === key ? null : key);

// Changing the target currency needs the server to re-derive the balances.
function changeTarget(code) {
  target.value = code;
  window.location = `${props.reloadPath}?currency=${code}`;
}

const token = document.querySelector('meta[name="csrf-token"]')?.content;
</script>

<template>
  <div class="space-y-5">
    <div v-if="buckets.length > 1" data-reveal class="is-revealed">
      <SegmentedControl v-model="mode" :options="modes" />
      <p class="mt-2 text-xs text-ink-500">
        <template v-if="mode === 'each'">
          Pay each currency on its own. Nothing is converted and no rate is locked.
        </template>
        <template v-else>
          Turn every balance into one currency. Each expense is converted once and stays at that figure.
        </template>
      </p>
    </div>

    <!-- Pay each currency in its own terms -->
    <Transition name="swap" mode="out-in">
      <div v-if="mode === 'each'" key="each" class="space-y-4">
        <section v-for="bucket in buckets" :key="bucket.currency.code" class="card overflow-hidden">
          <div class="flex items-center justify-between border-b border-ink-100 px-4 py-3">
            <span class="flex items-center gap-2">
              <span class="pill bg-brand-50 text-brand-700">{{ bucket.currency.code }}</span>
              <span class="text-sm text-ink-500">{{ bucket.currency.name }}</span>
            </span>
            <span v-if="bucket.locked" class="pill bg-positive-50 text-positive-700">rate locked</span>
          </div>

          <ul v-if="bucket.debts.length" class="divide-y divide-ink-100">
            <li v-for="debt in bucket.debts" :key="`${debt.from.id}-${debt.to.id}`">
              <button
                type="button"
                class="press flex w-full items-center gap-2 px-4 py-3 text-left"
                :aria-expanded="expanded === `${bucket.currency.code}-${debt.from.id}-${debt.to.id}`"
                @click="toggle(`${bucket.currency.code}-${debt.from.id}-${debt.to.id}`)"
              >
                <AvatarBubble :user="debt.from" size="xs" />
                <span class="min-w-0 flex-1 truncate text-sm">
                  <span class="font-medium text-ink-900">{{ debt.from.name.split(' ')[0] }}</span>
                  <span class="text-ink-400"> pays </span>
                  <span class="font-medium text-ink-900">{{ debt.to.name.split(' ')[0] }}</span>
                </span>
                <span class="tnum shrink-0 text-sm font-semibold text-ink-900">{{ debt.formatted }}</span>
                <AppIcon name="chevron-down" class="shrink-0 text-ink-400 transition" :class="{ 'rotate-180': expanded === `${bucket.currency.code}-${debt.from.id}-${debt.to.id}` }" />
              </button>
              <div
                v-if="expanded === `${bucket.currency.code}-${debt.from.id}-${debt.to.id}` && bucket.breakdown[debt.from.id]"
                class="space-y-1 bg-ink-50 px-4 py-3 text-xs text-ink-600"
              >
                <p class="font-medium text-ink-900">{{ debt.from.name.split(' ')[0] }}'s balance in {{ bucket.currency.code }}</p>
                <p v-for="(pair, index) in bucket.breakdown[debt.from.id].pairs" :key="index" class="flex justify-between gap-3">
                  <span>{{ pair.owes ? `Owes ${pair.name}` : `Owed by ${pair.name}` }}</span>
                  <span class="tnum">{{ pair.formatted }}</span>
                </p>
                <p class="flex justify-between gap-3 border-t border-ink-200 pt-1 font-medium text-ink-900">
                  <span>Balance</span><span class="tnum">{{ bucket.breakdown[debt.from.id].total }}</span>
                </p>
                <p class="pt-1 text-ink-500">Paid in as few payments as possible, so it may go to someone other than who it's owed to. Everyone still ends up square.</p>
              </div>
            </li>
          </ul>
          <p v-else class="px-4 py-4 text-sm text-ink-500">Nothing outstanding in {{ bucket.currency.code }}.</p>
        </section>

        <a :href="recordPath" class="btn-primary w-full"><AppIcon name="cash" />Record a payment</a>
      </div>

      <!-- Convert everything into one currency -->
      <div v-else key="one" class="space-y-4">
        <section class="card card-pad">
          <label class="label">Settle everything in</label>
          <select :value="target" class="input" @change="changeTarget($event.target.value)">
            <option v-for="currency in currencyList" :key="currency.code" :value="currency.code">
              {{ currency.code }} · {{ currency.name }}
            </option>
          </select>
          <p class="mt-1.5 text-xs text-ink-500">
            Defaults to {{ group.base_currency }}, the group's currency. Change it if you'd rather settle in
            something else.
          </p>
        </section>

        <section v-if="rateLines.length" class="card overflow-hidden">
          <div class="border-b border-ink-100 px-4 py-3">
            <h2 class="text-sm font-semibold text-ink-900">Rates</h2>
            <p class="mt-0.5 text-xs text-ink-500">
              The latest rate, for expenses added without one of their own. Change it if you settled on another.
            </p>
          </div>

          <div v-for="line in rateLines" :key="line.currency.code" class="flex items-center gap-2 border-b border-ink-100 px-4 py-3 last:border-0">
            <span class="shrink-0 text-xs text-ink-500">1 {{ line.currency.code }} =</span>
            <input
              v-model="rates[line.currency.code]"
              inputmode="decimal"
              :aria-label="`${line.currency.code} rate`"
              class="input tnum min-w-0 flex-1 py-2 text-sm"
            />
            <span class="shrink-0 text-xs text-ink-500">{{ target }}</span>
          </div>
        </section>

        <section v-if="review.length" class="card overflow-hidden">
          <div class="border-b border-ink-100 px-4 py-3">
            <h2 class="text-sm font-semibold text-ink-900">To convert</h2>
            <p class="mt-0.5 text-xs text-ink-500">
              Each one is converted once, at the rate shown, and stays at that figure.
            </p>
          </div>
          <ul class="divide-y divide-ink-100">
            <li v-for="row in review" :key="row.id" class="flex items-start gap-3 px-4 py-3">
              <a :href="row.path" class="min-w-0 flex-1">
                <span class="block truncate text-sm font-medium text-ink-900">{{ row.description }}</span>
                <span class="block text-xs text-ink-500">
                  {{ row.date }} ·
                  <template v-if="row.rate">{{ row.custom ? 'its own rate' : 'at' }} {{ row.rate }}</template>
                  <template v-else>needs a rate</template>
                </span>
              </a>
              <span class="shrink-0 text-right">
                <span class="tnum block text-sm font-semibold text-ink-900">{{ row.converted ?? '—' }}</span>
                <span class="tnum block text-xs text-ink-500">{{ row.source }}</span>
              </span>
            </li>
          </ul>
        </section>

        <section v-if="summary.transfers.length" class="card overflow-hidden">
          <div class="border-b border-ink-100 px-4 py-3">
            <h2 class="text-sm font-semibold text-ink-900">Then everyone pays</h2>
            <p v-if="summary.estimated" class="mt-0.5 text-xs text-sand-600">
              Based on today's estimate. Convert the expenses to fix these figures.
            </p>
          </div>
          <ul class="divide-y divide-ink-100">
            <li v-for="debt in summary.transfers" :key="`${debt.from.id}-${debt.to.id}`">
              <button
                type="button"
                class="press flex w-full items-center gap-2 px-4 py-3 text-left"
                :aria-expanded="expanded === `one-${debt.from.id}-${debt.to.id}`"
                @click="toggle(`one-${debt.from.id}-${debt.to.id}`)"
              >
                <AvatarBubble :user="debt.from" size="xs" />
                <span class="min-w-0 flex-1 truncate text-sm">
                  <span class="font-medium text-ink-900">{{ debt.from.name.split(' ')[0] }}</span>
                  <span class="text-ink-400"> pays </span>
                  <span class="font-medium text-ink-900">{{ debt.to.name.split(' ')[0] }}</span>
                </span>
                <span class="tnum shrink-0 text-sm font-semibold text-ink-900">{{ debt.formatted }}</span>
                <AppIcon name="chevron-down" class="shrink-0 text-ink-400 transition" :class="{ 'rotate-180': expanded === `one-${debt.from.id}-${debt.to.id}` }" />
              </button>
              <div
                v-if="expanded === `one-${debt.from.id}-${debt.to.id}` && summary.breakdown[debt.from.id]"
                class="space-y-2 bg-ink-50 px-4 py-3 text-xs text-ink-600"
              >
                <p class="font-medium text-ink-900">{{ debt.from.name.split(' ')[0] }}'s balance in {{ target }}</p>
                <div v-for="line in summary.breakdown[debt.from.id].lines" :key="line.currency" class="space-y-0.5">
                  <p v-for="(pair, index) in line.pairs" :key="index" class="flex justify-between gap-3">
                    <span>{{ pair.owes ? `Owes ${pair.name}` : `Owed by ${pair.name}` }}</span>
                    <span class="tnum">{{ pair.formatted }}</span>
                  </p>
                  <p v-if="line.currency !== target" class="flex justify-between gap-3 text-ink-500">
                    <span>{{ line.currency }} in {{ target }}</span>
                    <span class="tnum">{{ line.converted }}</span>
                  </p>
                </div>
                <p v-if="summary.breakdown[debt.from.id].rounding" class="flex justify-between gap-3 text-ink-500">
                  <span>Rounding</span><span class="tnum">{{ summary.breakdown[debt.from.id].rounding }}</span>
                </p>
                <p class="flex justify-between gap-3 border-t border-ink-200 pt-1 font-medium text-ink-900">
                  <span>Balance</span><span class="tnum">{{ summary.breakdown[debt.from.id].total }}</span>
                </p>
                <p class="text-ink-500">Paid in as few payments as possible, so it may go to someone other than who it's owed to. Everyone still ends up square.</p>
              </div>
            </li>
          </ul>
        </section>

        <p v-if="needsRate.length" class="rounded-xl bg-sand-50 px-4 py-3 text-sm text-sand-600">
          No rate on file for
          {{ needsRate.map((l) => l.currency.code).join(', ') }} yet — put one in above, or pay each
          currency on its own and convert nothing.
        </p>

        <button
          v-if="anyUnlocked"
          type="button"
          class="btn-primary w-full"
          :disabled="!canLock"
          @click="confirming = true"
        >
          <AppIcon name="lock" />
          Convert {{ review.length }} {{ review.length === 1 ? 'expense' : 'expenses' }}
        </button>
        <p v-else-if="foreignLines.length" class="rounded-xl bg-positive-50 px-4 py-3 text-sm text-positive-700">
          Every expense in this group is already converted to {{ target }}.
        </p>

        <a :href="recordPath" class="btn-secondary w-full"><AppIcon name="cash" />Record a payment instead</a>
      </div>
    </Transition>

    <BottomSheet :open="confirming" title="Convert these expenses?" @close="confirming = false">
      <p class="text-sm text-ink-600">
        {{ review.length }} {{ review.length === 1 ? 'expense' : 'expenses' }} will be converted into
        <span class="font-semibold text-ink-900">{{ target }}</span> at the rates listed and fixed there.
        Ones added with their own rate keep it.
      </p>
      <p class="mt-3 text-sm text-ink-600">
        The original amounts and currencies are kept. This only decides what the group's balances are counted in.
      </p>

      <template #footer>
        <form :action="settlePath" method="post" class="sheet-actions">
          <input type="hidden" name="authenticity_token" :value="token" />
          <input type="hidden" name="currency" :value="target" />
          <input v-for="(rate, code) in rates" :key="code" type="hidden" :name="`rates[${code}]`" :value="rate" />
          <button type="button" class="sheet-action sheet-action-quiet" @click="confirming = false"><AppIcon name="x" />Not yet</button>
          <button type="submit" class="sheet-action sheet-action-primary"><AppIcon name="lock" />Convert</button>
        </form>
      </template>
    </BottomSheet>
  </div>
</template>

<style scoped>
.swap-enter-active,
.swap-leave-active {
  transition:
    opacity 0.2s ease,
    transform 0.26s cubic-bezier(0.22, 1, 0.36, 1);
}
.swap-enter-from {
  opacity: 0;
  transform: translateY(10px);
}
.swap-leave-to {
  opacity: 0;
  transform: translateY(-6px);
}
</style>
