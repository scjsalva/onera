<script setup>
// Which of your budgets your share of a new expense goes into, with what each
// would have left afterwards.
defineProps({
  budgets: { type: Array, default: () => [] },
});
const selected = defineModel({ type: Array, default: () => [] });

const toggle = (id) => {
  selected.value = selected.value.includes(id) ? selected.value.filter((x) => x !== id) : [...selected.value, id];
};
</script>

<template>
  <section v-if="budgets.length">
    <h3 class="mb-2 text-sm font-semibold text-ink-900">Your budgets</h3>
    <div class="card divide-y divide-ink-100 overflow-hidden">
      <label v-for="budget in budgets" :key="budget.id" class="flex items-center gap-3 px-4 py-3">
        <input
          type="checkbox"
          class="h-5 w-5 rounded accent-brand-600"
          :checked="selected.includes(budget.id)"
          @change="toggle(budget.id)"
        />
        <span class="min-w-0 flex-1 truncate font-medium text-ink-900">{{ budget.name }}</span>
        <span v-if="!selected.includes(budget.id) || !budget.after" class="shrink-0 text-xs text-ink-500 tnum">
          {{ budget.left.formatted }} left
        </span>
        <span
          v-else
          class="shrink-0 text-xs tnum"
          :class="budget.over ? 'font-semibold text-negative-600' : 'text-ink-500'"
        >
          {{ budget.over ? `${budget.after.formatted.replace('-', '')} over` : `${budget.after.formatted} left after this` }}
        </span>
      </label>
    </div>
    <p v-if="budgets.some((b) => b.over && selected.includes(b.id))" class="mt-2 text-xs font-medium text-negative-600">
      This takes you over budget.
    </p>
  </section>
</template>
