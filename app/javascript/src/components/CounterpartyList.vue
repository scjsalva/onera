<script setup>
import { ref } from 'vue';
import http from '@/lib/http';
import AvatarBubble from './AvatarBubble.vue';
import AppIcon from './AppIcon.vue';
import BreakdownSheet from './BreakdownSheet.vue';

// Who you owe and who owes you, netted across groups. Tapping a person shows
// what their balance is made of, the same way every breakdown is shown.
const props = defineProps({
  people: { type: [Array, String], default: () => [] },
});

const rows = typeof props.people === 'string' ? JSON.parse(props.people) : props.people;

// "2 groups", "1 group and direct", "direct": a debt outside any group is not a group.
function where(breakdown) {
  const groups = breakdown.filter((line) => !line.direct).length;
  const parts = [];
  if (groups) parts.push(`${groups} ${groups === 1 ? 'group' : 'groups'}`);
  if (breakdown.some((line) => line.direct)) parts.push('direct');
  return parts.join(' and ');
}

const sheet = ref({ open: false });

async function show(person) {
  sheet.value = { open: true, loading: true, title: person.name };
  try {
    const { data } = await http.get(`/receipts/${person.id}.json`);
    sheet.value = { open: true, ...data };
  } catch {
    sheet.value = { open: true, title: person.name, error: "Couldn't load it. Try again." };
  }
}
</script>

<template>
  <ul class="card divide-y divide-ink-100 overflow-hidden">
    <li v-for="person in rows" :key="person.id">
      <button
        type="button"
        class="press flex w-full items-center gap-3 px-4 py-3 text-left transition hover:bg-ink-50"
        @click="show(person)"
      >
        <AvatarBubble :user="person" size="sm" />
        <span class="min-w-0 flex-1">
          <span class="block truncate font-medium text-ink-900">{{ person.name }}</span>
          <span class="text-xs text-ink-500">
            {{ person.net_minor > 0 ? 'owes you' : 'you owe' }}
            · {{ where(person.breakdown) }}
          </span>
        </span>
        <span
          class="tnum shrink-0 font-semibold"
          :class="person.net_minor > 0 ? 'text-positive-600' : 'text-negative-600'"
        >
          {{ person.formatted.replace('-', '') }}
        </span>
        <AppIcon name="chevron-right" class="shrink-0 text-ink-400" />
      </button>
    </li>
  </ul>
  <BreakdownSheet v-bind="sheet" @close="sheet = { open: false }" />
</template>
