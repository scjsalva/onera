<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import AppIcon from './AppIcon.vue';
import BottomSheet from './BottomSheet.vue';
import MoneyField from './MoneyField.vue';
import SegmentedControl from './SegmentedControl.vue';
import SplitEditor from './SplitEditor.vue';
import PersonPicker from './PersonPicker.vue';
import CalcButton from './CalcButton.vue';
import BudgetPicker from './BudgetPicker.vue';
import http from '@/lib/http';
import { formatMinor, toMinor } from '@/lib/money';

// Adding or editing an expense.
//
// Everything shown here is a preview. The split figures come from the server
// so the numbers on screen are the ones that will be stored, but the form
// still posts raw inputs and Rails recalculates from scratch on submit.
const props = defineProps({
  open: { type: Boolean, default: false },
  groups: { type: [Array, String], default: () => [] },
  currencies: { type: [Array, String], default: () => [] },
  members: { type: [Array, String], default: () => [] },
  // People you can split with when there is no group: the ones you've added.
  friends: { type: [Array, String], default: () => [] },
  categories: { type: [Array, String], default: () => [] },
  groupId: { type: [Number, String], default: null },
  currentUserId: { type: [Number, String], default: null },
  expense: { type: [Object, String], default: null },
  // The group's shared fund, if it has one. It can pay, but never shares.
  fund: { type: [Object, String], default: null },
  action: { type: String, default: '/expenses' },
  method: { type: String, default: 'post' },
});
const emit = defineEmits(['close']);

// Today in Manila as YYYY-MM-DD, whatever the device's own zone says.
// toISOString() is UTC, which is still yesterday until 8am there.
const manilaToday = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Manila' }).format(new Date());

const parse = (value, fallback) => {
  if (value === null || value === undefined || value === '') return fallback;
  return typeof value === 'string' ? JSON.parse(value) : value;
};

const groupList = parse(props.groups, []);
const currencyList = parse(props.currencies, []);
const categoryList = parse(props.categories, []);
const existing = parse(props.expense, null);
const friendList = parse(props.friends, []);
const memberList = ref(parse(props.members, []));
const fund = ref(parse(props.fund, null));
// The fund can pay, so it sits with the payers and nowhere else.
const payerPeople = computed(() => (fund.value ? [...memberList.value, fund.value] : memberList.value));

const step = ref(1);
const saving = ref(false);
const preview = ref(null);
const previewing = ref(false);
// Set when the server could not be reached. Saving needs a server-checked
// split, so without this the button simply stays dead and says nothing.
const offline = ref(null);

const form = ref({
  group_id: existing?.group_id ?? (props.groupId ? Number(props.groupId) : null),
  description: existing?.description ?? '',
  amount: existing?.amount ?? '',
  currency_code: existing?.currency_code ?? currencyList[0]?.code ?? 'PHP',
  spent_on: existing?.spent_on ?? manilaToday(),
  category_id: existing?.category_id ?? null,
  notes: existing?.notes ?? '',
  split_method: existing?.split_method ?? 'equal',
  payers: existing?.payers ?? [],
  participants: existing?.participants ?? [],
  // Blank means the latest rate; settle-up converts at whatever it is then.
  exchange_rate: existing?.exchange_rate ?? '',
  // Or what the bank charged, which works the rate out exactly.
  converted_amount: '',
  // Blank means a single expense. The date field doubles as the first due date.
  terms: existing?.installments?.terms ?? '',
  // Charges on top of one month: { number, amount, label }.
  fees: (existing?.installments?.fees ?? []).map((fee) => ({ ...fee, number: Number(fee.number) })),
  // Charges on the whole expense: { amount, label, user_id }. No user_id means
  // shared the same way as the bill.
  charges: (existing?.fees ?? []).map((fee) => ({ ...fee, user_id: fee.user_id ?? null })),
});

function addCharge() {
  form.value.charges.push({ amount: '', label: '', user_id: null });
}

function removeCharge(index) {
  form.value.charges.splice(index, 1);
}

function addFee() {
  form.value.fees.push({ number: 1, amount: '', label: '' });
}

function removeFee(index) {
  form.value.fees.splice(index, 1);
}

const feesValid = computed(() =>
  form.value.fees.every((fee) => Number(fee.amount) > 0 && fee.number >= 1 && fee.number <= Number(form.value.terms))
);

// A plan stays a plan once saved: turning it back into one expense would mean
// voiding every month but one, which is better done by voiding and re-adding.
const inPlan = Boolean(existing?.installments);
const installments = ref(inPlan);
const hold = ref(false);
const budgetIds = ref([]);
const termsValid = computed(() => {
  const terms = Number(form.value.terms);
  return Number.isInteger(terms) && terms >= 2 && terms <= 120;
});
const perInstallment = computed(() => {
  if (!installments.value || !termsValid.value || !(Number(form.value.amount) > 0)) return null;
  return formatMinor(Math.floor(toMinor(form.value.amount, exponent.value) / Number(form.value.terms)), activeCurrency.value);
});

const chargesValid = computed(() => form.value.charges.every((fee) => Number(fee.amount) > 0));
const chargesMinor = computed(() =>
  form.value.charges.reduce((sum, fee) => sum + toMinor(fee.amount, exponent.value), 0)
);
const totalWithCharges = computed(() =>
  formatMinor(toMinor(form.value.amount, exponent.value) + chargesMinor.value, activeCurrency.value)
);
// Plans have their own fees, on a month.
const postedCharges = computed(() => (installments.value ? [] : form.value.charges));

// Who a fee can go on: anyone who paid or shares the bill.
const involvedPeople = computed(() => {
  const ids = [...new Set([...form.value.participants, ...form.value.payers].map((p) => p.user_id))]
    .filter((id) => id !== fund.value?.id);
  return ids.map((id) => ({
    id,
    name: payerPeople.value.find((m) => m.id === id)?.name ?? (id === Number(props.currentUserId) ? 'You' : 'Someone'),
  }));
});

watch(involvedPeople, (people) => {
  form.value.charges.forEach((fee) => {
    if (fee.user_id && !people.some((p) => p.id === fee.user_id)) fee.user_id = null;
  });
});

const personal = computed(() => !form.value.group_id);
// A groupless expense shared with somebody. Solo means only you are on it.
const sharedDirectly = computed(() => personal.value && form.value.participants.length > 1);
const solo = computed(() => personal.value && !sharedDirectly.value);
const activeCurrency = computed(() => currencyList.find((c) => c.code === form.value.currency_code));
const exponent = computed(() => activeCurrency.value?.exponent ?? 2);

// More than one payer means the expense total is whatever they actually put in
// between them, not the figure typed on the first step. Everything downstream -
// the split preview, the split editor, the amount that gets posted - reads
// `form.amount`, so keeping that in step is all it takes.
const manyPayers = computed(() => form.value.payers.length > 1);
const payerTotalMinor = computed(() =>
  form.value.payers.reduce((sum, payer) => sum + toMinor(payer.amount, exponent.value), 0)
);
const payerTotal = computed(() => formatMinor(payerTotalMinor.value, activeCurrency.value));

// Back to a plain editable figure: no grouping, and no decimals on a currency
// that has none.
function minorToInput(minor, places) {
  if (places === 0) return String(minor);

  const digits = String(Math.abs(minor)).padStart(places + 1, '0');
  const body = `${digits.slice(0, -places)}.${digits.slice(-places)}`;
  return minor < 0 ? `-${body}` : body;
}

const payerIds = computed({
  get: () => form.value.payers.map((p) => p.user_id),
  set: () => {},
});

const splitMethods = [
  { value: 'equal', label: 'Equally' },
  { value: 'shares', label: 'Shares' },
  { value: 'percentage', label: 'Percent' },
  { value: 'fixed', label: 'Exact' },
];

// Who can be involved, and which currency is implied, both follow the group.
// Runs immediately as well as on change: opening the composer from inside a
// group preselects it, and with no change event the members would never load.
watch(
  () => form.value.group_id,
  async (groupId) => {
    if (!groupId) {
      // Outside a group you split with friends, and by default with nobody.
      memberList.value = friendList;
      fund.value = null;
      if (!existing) {
        form.value.payers = props.currentUserId ? [ { user_id: Number(props.currentUserId), amount: '' } ] : [];
        form.value.participants = props.currentUserId ? [ { user_id: Number(props.currentUserId), split_value: null } ] : [];
      }
      return;
    }

    // Editing already has its members and its own currency; don't refetch or
    // overwrite what the expense was saved with.
    if (existing && memberList.value.length) return;

    let data;
    try {
      ({ data } = await http.get(`/groups/${groupId}/memberships.json`));
    } catch {
      offline.value = "Could not load who is in this group.";
      return;
    }

    offline.value = null;
    memberList.value = data.members;
    fund.value = data.fund ?? null;
    if (existing) return;

    form.value.currency_code = data.base_currency;
    form.value.payers = props.currentUserId ? [{ user_id: Number(props.currentUserId), amount: '' }] : [];
    form.value.participants = data.members.map((m) => ({ user_id: m.id, split_value: null }));
  },
  { immediate: true }
);

function retry() {
  offline.value = null;
  if (form.value.group_id && !memberList.value.length) {
    // Re-run the members fetch by nudging the watcher.
    const id = form.value.group_id;
    form.value.group_id = null;
    nextTick(() => (form.value.group_id = id));
    return;
  }
  fetchPreview();
}

function togglePayer(userId) {
  const index = form.value.payers.findIndex((p) => p.user_id === userId);
  if (index >= 0) form.value.payers.splice(index, 1);
  else form.value.payers.push({ user_id: userId, amount: '' });

  // A single payer always covers the whole amount, so we fill it for them.
  if (form.value.payers.length === 1) form.value.payers[0].amount = form.value.amount;
}

function toggleParticipant(userId) {
  const index = form.value.participants.findIndex((p) => p.user_id === userId);
  if (index >= 0) form.value.participants.splice(index, 1);
  else form.value.participants.push({ user_id: userId, split_value: null });
}

watch(
  () => form.value.amount,
  (amount) => {
    if (form.value.payers.length === 1) form.value.payers[0].amount = amount;
  }
);

watch(
  [ () => form.value.payers, exponent ],
  () => {
    if (!manyPayers.value) return;

    const next = minorToInput(payerTotalMinor.value, exponent.value);
    if (next !== form.value.amount) form.value.amount = next;
  },
  // Immediate as well, so opening an expense whose payers already disagree with
  // its total shows the figure it is going to be saved with.
  { deep: true, immediate: true }
);

// A rate typed for one currency means nothing for another.
watch(() => form.value.currency_code, () => { form.value.exchange_rate = ''; form.value.converted_amount = ''; });
// One or the other: typing either clears the one it replaces.
watch(() => form.value.exchange_rate, (value) => { if (value) form.value.converted_amount = ''; });
watch(() => form.value.converted_amount, (value) => { if (value) form.value.exchange_rate = ''; });

let previewTimer = null;
watch(
  () => [form.value.amount, form.value.currency_code, form.value.exchange_rate, form.value.converted_amount, form.value.split_method, form.value.participants, form.value.payers, form.value.group_id, postedCharges.value, form.value.spent_on, form.value.terms, installments.value],
  () => {
    clearTimeout(previewTimer);
    if (!form.value.amount) {
      preview.value = null;
      return;
    }
    previewing.value = true;
    previewTimer = setTimeout(fetchPreview, 260);
  },
  { deep: true }
);

async function fetchPreview() {
  try {
    const { data } = await http.post('/api/split_previews', {
      group_id: form.value.group_id,
      amount: form.value.amount,
      currency_code: form.value.currency_code,
      exchange_rate: form.value.exchange_rate,
      converted_amount: installments.value ? '' : form.value.converted_amount,
      split_method: form.value.split_method,
      participants: solo.value ? [] : form.value.participants,
      payers: solo.value ? [] : form.value.payers,
      fees: postedCharges.value.map((fee) => ({ amount: fee.amount, user_id: fee.user_id })),
      spent_on: form.value.spent_on,
      terms: installments.value ? form.value.terms : null,
      budgets: existing ? null : 1,
    });
    preview.value = data;
    offline.value = null;
  } catch {
    preview.value = null;
    offline.value = "Could not check the split just now.";
  } finally {
    previewing.value = false;
  }
}

onMounted(() => {
  if (form.value.amount) fetchPreview();
});

const conversion = computed(() => preview.value?.conversion);

const canContinue = computed(
  () => form.value.description.trim() && Number(form.value.amount) > 0 &&
    (installments.value ? termsValid.value && feesValid.value : chargesValid.value)
);
const canSave = computed(() => canContinue.value && (solo.value || preview.value?.valid));

const formEl = ref(null);
function submit() {
  saving.value = true;
  formEl.value.submit();
}

const token = document.querySelector('meta[name="csrf-token"]')?.content;
const sheetTitle = computed(() => (existing ? 'Edit expense' : step.value === 1 ? 'New expense' : 'Who and how'));
</script>

<template>
  <BottomSheet :open="open" :title="sheetTitle" max-width="max-w-xl" @close="emit('close')">
    <form ref="formEl" :action="action" method="post" class="space-y-5 pt-1">
      <input type="hidden" name="authenticity_token" :value="token" />
      <input v-if="method !== 'post'" type="hidden" name="_method" :value="method" />
      <!-- The authoritative fields. Kept outside the step branches: a v-if
           removes its inputs from the DOM, so anything named inside step one
           would simply not be submitted from step two. -->
      <input type="hidden" name="expense[group_id]" :value="form.group_id || ''" />
      <input type="hidden" name="expense[split_method]" :value="form.split_method" />
      <input type="hidden" name="expense[description]" :value="form.description" />
      <input type="hidden" name="expense[amount]" :value="form.amount" />
      <input type="hidden" name="expense[currency_code]" :value="form.currency_code" />
      <input type="hidden" name="expense[exchange_rate]" :value="form.exchange_rate" />
      <input v-if="!installments" type="hidden" name="expense[converted_amount]" :value="form.converted_amount" />
      <input type="hidden" name="expense[spent_on]" :value="form.spent_on" />
      <input type="hidden" name="expense[category_id]" :value="form.category_id ?? ''" />
      <input type="hidden" name="expense[notes]" :value="form.notes ?? ''" />
      <input v-if="hold" type="hidden" name="expense[hold]" value="1" />
      <template v-if="!existing">
        <input type="hidden" name="expense[budget_ids][]" value="" />
        <input v-for="id in budgetIds" :key="`b${id}`" type="hidden" name="expense[budget_ids][]" :value="id" />
      </template>
      <template v-if="installments">
        <input type="hidden" name="expense[installments][terms]" :value="form.terms" />
        <input type="hidden" name="expense[installments][start_on]" :value="form.spent_on" />
        <template v-for="(fee, index) in form.fees" :key="`f${index}`">
          <input type="hidden" :name="`expense[installments][fees][${index}][number]`" :value="fee.number" />
          <input type="hidden" :name="`expense[installments][fees][${index}][amount]`" :value="fee.amount" />
          <input type="hidden" :name="`expense[installments][fees][${index}][label]`" :value="fee.label" />
        </template>
      </template>
      <template v-for="(fee, index) in postedCharges" :key="`c${index}`">
        <input type="hidden" :name="`expense[fees][${index}][amount]`" :value="fee.amount" />
        <input type="hidden" :name="`expense[fees][${index}][label]`" :value="fee.label" />
        <input type="hidden" :name="`expense[fees][${index}][user_id]`" :value="fee.user_id ?? ''" />
      </template>
      <template v-for="(payer, index) in form.payers" :key="`p${payer.user_id}`">
        <input type="hidden" :name="`expense[payers][${index}][user_id]`" :value="payer.user_id" />
        <input type="hidden" :name="`expense[payers][${index}][amount]`" :value="payer.amount" />
      </template>
      <template v-for="(person, index) in form.participants" :key="`s${person.user_id}`">
        <input type="hidden" :name="`expense[participants][${index}][user_id]`" :value="person.user_id" />
        <input
          type="hidden"
          :name="`expense[participants][${index}][split_value]`"
          :value="person.split_value ?? ''"
        />
      </template>

      <!-- Step 1: what and how much -->
      <Transition name="step" mode="out-in">
        <div v-if="step === 1" key="details" class="space-y-5">
          <div>
            <input
              v-model="form.description"
              placeholder="What was it for?"
              autocomplete="off"
              class="input border-0 border-b border-ink-200 text-lg font-medium shadow-none focus:border-brand-500 focus:ring-0"
            />
          </div>

          <div data-guide="expense-amount">
            <MoneyField
              v-model="form.amount"
              v-model:currency="form.currency_code"
              :currencies="currencyList"
              :readonly="manyPayers"
            />
            <p v-if="manyPayers" class="mt-2 pl-1 text-xs text-ink-500">
              Adds up from what each person paid — change it on the next step.
            </p>
            <!-- The guide figure. Deliberately quiet, and honest about being an
                 estimate: the rate that counts is chosen at settle-up. -->
            <Transition name="fade-slide">
              <p v-if="conversion?.applicable" class="mt-2 flex items-start gap-1.5 pl-1 text-xs leading-relaxed text-ink-500">
                <svg class="mt-0.5 icon-sm shrink-0 text-ink-400" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M8 7h12m0 0l-3-3m3 3l-3 3M16 17H4m0 0l3 3m-3-3l3-3" />
                </svg>
                <span v-if="conversion.unavailable">
                  No {{ conversion.target.code }} rate on file yet. Enter one below or when you settle up.
                </span>
                <span v-else-if="!conversion.estimated">
                  <span class="font-semibold text-ink-700">{{ conversion.amount.formatted }}</span>
                  at your rate. Settle-up converts it at this rate.
                </span>
                <span v-else>
                  About <span class="font-semibold text-ink-700">{{ conversion.amount.formatted }}</span>
                  at {{ conversion.rate }}. Settle-up converts it at the latest rate unless you set one.
                </span>
              </p>
            </Transition>
            <div v-if="conversion?.applicable" class="mt-3" data-guide="expense-rate">
              <label class="label" for="expense-rate">Rate <span class="font-normal text-ink-400">(optional)</span></label>
              <div class="flex items-center gap-2 text-sm text-ink-600">
                <span class="shrink-0 tnum">1 {{ form.currency_code }} =</span>
                <input
                  id="expense-rate"
                  v-model.trim="form.exchange_rate"
                  type="text"
                  inputmode="decimal"
                  class="input min-w-0 flex-1 tnum"
                  :placeholder="conversion.latest_rate || ''"
                  aria-label="Exchange rate"
                />
                <span class="shrink-0">{{ conversion.target.code }}</span>
              </div>
              <template v-if="!installments">
                <label class="label mt-3" for="expense-converted">Or what you were charged <span class="font-normal text-ink-400">(optional)</span></label>
                <div class="flex items-center gap-2 text-sm text-ink-600">
                  <input
                    id="expense-converted"
                    v-model.trim="form.converted_amount"
                    type="text"
                    inputmode="decimal"
                    class="input min-w-0 flex-1 tnum"
                    :placeholder="conversion.amount_input || ''"
                    aria-label="Amount charged"
                  />
                  <span class="shrink-0">{{ conversion.target.code }}</span>
                </div>
                <p v-if="form.converted_amount && !conversion.estimated" class="mt-1 pl-1 text-xs text-ink-500">
                  Works out to 1 {{ form.currency_code }} = {{ conversion.rate }} {{ conversion.target.code }}.
                </p>
              </template>
            </div>
          </div>

          <div class="grid grid-cols-2 gap-3">
            <div>
              <label class="label">{{ installments ? 'First installment' : 'Date' }}</label>
              <input v-model="form.spent_on" type="date" class="input" />
            </div>
            <div>
              <label class="label">Category</label>
              <select v-model="form.category_id" class="input">
                <option :value="null">None</option>
                <option v-for="category in categoryList" :key="category.id" :value="category.id">
                  {{ category.name }}
                </option>
              </select>
            </div>
          </div>

          <div v-if="!existing" data-guide="expense-hold">
            <label class="flex items-center gap-2 text-sm font-medium text-ink-700">
              <input v-model="hold" type="checkbox" class="rounded border-ink-300" />
              Put on hold
            </label>
            <p class="mt-1 pl-6 text-xs leading-relaxed text-ink-500">
              Everyone can see it, but nobody owes anything until you release it. Handy while the final amount is
              still coming.
            </p>
          </div>

          <div data-guide="expense-installments">
            <label class="flex items-center gap-2 text-sm font-medium text-ink-700">
              <input v-model="installments" type="checkbox" :disabled="inPlan" class="rounded border-ink-300" />
              Pay in monthly installments
            </label>
            <Transition name="fade-slide">
              <div v-if="installments" class="mt-2 flex items-center gap-3">
                <input
                  v-model="form.terms"
                  type="number"
                  inputmode="numeric"
                  min="2"
                  max="120"
                  placeholder="Months"
                  aria-label="Number of installments"
                  class="input w-28"
                />
                <p class="min-w-0 flex-1 text-xs leading-relaxed text-ink-500">
                  <template v-if="perInstallment">About {{ perInstallment }} a month. </template>
                  Each month counts towards balances once its date arrives.
                </p>
              </div>
            </Transition>
            <div v-if="installments && termsValid" class="mt-3 space-y-2">
              <div v-for="(fee, index) in form.fees" :key="index" class="flex items-center gap-2">
                <input
                  v-model="fee.amount"
                  type="text"
                  inputmode="decimal"
                  placeholder="Fee"
                  aria-label="Fee amount"
                  class="input w-24 tnum"
                />
                <CalcButton v-model="fee.amount" :places="exponent" />
                <select v-model.number="fee.number" aria-label="Which installment" class="input w-24">
                  <option v-for="n in Number(form.terms)" :key="n" :value="n">Month {{ n }}</option>
                </select>
                <input v-model="fee.label" placeholder="What for" aria-label="What the fee is for" maxlength="60" class="input min-w-0 flex-1" />
                <button type="button" class="press grid h-9 w-9 shrink-0 place-items-center rounded-full text-ink-400 transition hover:bg-negative-50 hover:text-negative-600" aria-label="Remove" title="Remove" @click="removeFee(index)"><AppIcon name="x" /></button>
              </div>
              <button type="button" class="text-xs font-semibold text-brand-600" @click="addFee">+ Add a fee or charge</button>
              <p v-if="form.fees.length" class="text-xs text-ink-500">
                Added on top of that month and shared the same way as the rest.
              </p>
            </div>
          </div>

          <div v-if="!installments" class="space-y-2">
            <div v-for="(fee, index) in form.charges" :key="index" class="space-y-2 rounded-xl bg-ink-50 p-2">
              <div class="flex items-center gap-2">
                <input
                  v-model="fee.amount"
                  type="text"
                  inputmode="decimal"
                  placeholder="Fee"
                  aria-label="Fee amount"
                  class="input w-24 tnum"
                />
                <CalcButton v-model="fee.amount" :places="exponent" />
                <input
                  v-model="fee.label"
                  placeholder="Service charge, bank fee…"
                  aria-label="What the fee is for"
                  maxlength="60"
                  class="input min-w-0 flex-1"
                />
                <button type="button" class="press grid h-9 w-9 shrink-0 place-items-center rounded-full text-ink-400 transition hover:bg-negative-50 hover:text-negative-600" aria-label="Remove" title="Remove" @click="removeCharge(index)"><AppIcon name="x" /></button>
              </div>
              <select v-if="!solo" v-model="fee.user_id" aria-label="Who pays the fee" class="input">
                <option :value="null">Shared like the bill</option>
                <option v-for="person in involvedPeople" :key="person.id" :value="person.id">All on {{ person.name }}</option>
              </select>
            </div>
            <button type="button" class="text-xs font-semibold text-brand-600" @click="addCharge">+ Add a fee or charge</button>
            <p v-if="form.charges.length && Number(form.amount) > 0" class="text-xs text-ink-500">
              <span class="tnum font-semibold text-ink-700">{{ totalWithCharges }}</span> in all. Fees sit on top of the
              amount above and count as paid by whoever paid the bill.
            </p>
          </div>

          <div v-if="groupList.length" data-guide="expense-where">
            <label class="label">Where does it go?</label>
            <div class="flex flex-wrap gap-2">
              <button
                type="button"
                :class="[
                  'press rounded-full border px-3.5 py-1.5 text-sm font-medium',
                  !form.group_id ? 'border-brand-600 bg-brand-50 text-brand-800' : 'border-ink-200 bg-surface text-ink-600',
                ]"
                @click="form.group_id = null"
              >
                No group
              </button>
              <button
                v-for="group in groupList"
                :key="group.id"
                type="button"
                :class="[
                  'press rounded-full border px-3.5 py-1.5 text-sm font-medium',
                  form.group_id === group.id
                    ? 'border-brand-600 bg-brand-50 text-brand-800'
                    : 'border-ink-200 bg-surface text-ink-600',
                ]"
                @click="form.group_id = group.id"
              >
                {{ group.name }}
              </button>
            </div>
          </div>

          <!-- Splitting without a group: only people you've added appear, and
               picking nobody leaves it as your own expense. -->
          <Transition name="fade-slide">
            <div v-if="personal && friendList.length">
              <label class="label">Split with someone?</label>
              <PersonPicker
                :people="friendList"
                :selected="form.participants.map((p) => p.user_id).filter((id) => id !== Number(currentUserId))"
                @toggle="toggleParticipant"
              />
              <p class="mt-1.5 text-xs text-ink-500">
                {{ sharedDirectly ? 'They can see this expense and it affects what you owe each other.'
                                  : 'Leave empty and it stays your own expense.' }}
              </p>
            </div>
          </Transition>

          <details class="group">
            <summary class="cursor-pointer list-none text-sm font-medium text-ink-500 transition hover:text-ink-700">
              <span class="inline-flex items-center gap-1">
                Add a note
                <svg class="icon-md transition-transform group-open:rotate-180" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M19 9l-7 7-7-7" />
                </svg>
              </span>
            </summary>
            <textarea v-model="form.notes" rows="2" class="input mt-2" placeholder="Anything worth remembering" />
          </details>

          <BudgetPicker v-if="solo" v-model="budgetIds" :budgets="preview?.budgets || []" />
        </div>

        <!-- Step 2: who paid, who shares -->
        <div v-else key="split" class="space-y-6">
          <section>
            <div class="mb-2 flex items-baseline justify-between">
              <h3 class="text-sm font-semibold text-ink-900">Paid by</h3>
              <span v-if="form.payers.length > 1" class="text-xs text-ink-500">Tap an amount to adjust</span>
            </div>
            <PersonPicker :people="payerPeople" :selected="payerIds" @toggle="togglePayer" />

            <Transition name="fade-slide">
              <div v-if="form.payers.length > 1" class="mt-3 space-y-2">
                <div
                  v-for="payer in form.payers"
                  :key="payer.user_id"
                  class="flex items-center gap-3 rounded-xl bg-ink-50 px-3 py-2"
                >
                  <span class="min-w-0 flex-1 truncate text-sm font-medium text-ink-700">
                    {{ payerPeople.find((m) => m.id === payer.user_id)?.name }}
                  </span>
                  <div class="w-40 shrink-0">
                    <MoneyField
                      v-model="payer.amount"
                      :currency="form.currency_code"
                      :currencies="currencyList"
                      :currency-picker="false"
                      size="sm"
                    />
                  </div>
                </div>

                <div class="flex items-baseline justify-between px-3 pt-0.5">
                  <span class="text-xs text-ink-500">Total paid</span>
                  <span class="tnum text-sm font-semibold text-ink-900">{{ payerTotal }}</span>
                </div>
              </div>
            </Transition>
          </section>

          <section>
            <h3 class="mb-2 text-sm font-semibold text-ink-900">Split between</h3>
            <PersonPicker
              :people="memberList"
              :selected="form.participants.map((p) => p.user_id)"
              @toggle="toggleParticipant"
            />
          </section>

          <section>
            <h3 class="mb-2 text-sm font-semibold text-ink-900">How</h3>
            <SegmentedControl v-model="form.split_method" :options="splitMethods" />
          </section>

          <SplitEditor
            v-model="form.participants"
            :people="memberList"
            :method="form.split_method"
            :preview="preview"
            :previewing="previewing"
            :currency="activeCurrency"
          />

          <BudgetPicker v-model="budgetIds" :budgets="preview?.budgets || []" />
        </div>
      </Transition>
    </form>

    <template #footer>
      <Transition name="fade-slide">
        <div v-if="offline" class="hairline-t flex items-center gap-3 px-5 py-2.5 text-xs text-negative-600">
          <span class="min-w-0 flex-1">{{ offline }} Check your connection.</span>
          <button type="button" class="shrink-0 font-semibold underline underline-offset-2" @click="retry">
            Try again
          </button>
        </div>
      </Transition>

      <div class="sheet-actions">
        <button v-if="step === 2" type="button" class="sheet-action sheet-action-quiet" @click="step = 1">
          <AppIcon name="arrow-left" />
          Back
        </button>

        <button
          v-if="step === 1 && !solo"
          data-guide="expense-next"
          type="button"
          class="sheet-action sheet-action-primary"
          :disabled="!canContinue"
          @click="step = 2"
        >
          <AppIcon name="arrow-right" />
          Continue
        </button>

        <button
          v-else
          type="button"
          class="sheet-action sheet-action-primary"
          :disabled="!canSave || saving"
          @click="submit"
        >
          <span class="inline-flex items-center justify-center gap-2">
            <svg v-if="saving" class="icon-md animate-spin" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="3" />
              <path class="opacity-90" fill="currentColor" d="M4 12a8 8 0 018-8v3a5 5 0 00-5 5H4z" />
            </svg>
            <AppIcon v-else :name="hold ? 'pause' : 'check'" />
            {{ existing ? 'Save changes' : hold ? 'Add and hold' : installments ? 'Add installments' : 'Add expense' }}
          </span>
        </button>
      </div>
    </template>
  </BottomSheet>
</template>

<style scoped>
.step-enter-active,
.step-leave-active {
  transition:
    opacity 0.2s ease,
    transform 0.28s cubic-bezier(0.22, 1, 0.36, 1);
}
.step-enter-from {
  opacity: 0;
  transform: translateX(18px);
}
.step-leave-to {
  opacity: 0;
  transform: translateX(-18px);
}

.fade-slide-enter-active,
.fade-slide-leave-active {
  transition:
    opacity 0.22s ease,
    transform 0.22s cubic-bezier(0.22, 1, 0.36, 1);
}
.fade-slide-enter-from,
.fade-slide-leave-to {
  opacity: 0;
  transform: translateY(-4px);
}
</style>
