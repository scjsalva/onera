<script setup>
import * as Turbo from '@hotwired/turbo';
import { computed, nextTick, onBeforeUnmount, onMounted, ref } from 'vue';
import AppIcon from './AppIcon.vue';
import BottomSheet from './BottomSheet.vue';
import { topics as buildTopics, tourState } from '@/lib/guide';

// The guide: a "?" on every screen that opens a list of topics, each with a
// walk-through that points at the real thing on the real page. It can be
// opened again whenever someone gets lost.
const props = defineProps({
  groupId: { type: [Number, String], default: null },
});

const topics = buildTopics({ groupId: props.groupId });
const listOpen = ref(false);
const SEEN = 'onera:guide-seen';
const nudge = ref(false);

// The tour itself.
const topic = ref(null);
const index = ref(0);
const rect = ref(null);
const showing = ref(false);
let element = null;
let leaving = false;

const step = computed(() => topic.value?.steps[index.value]);
const last = computed(() => topic.value && index.value === topic.value.steps.length - 1);

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function visible(selector) {
  return [...document.querySelectorAll(selector)].find((node) => {
    const box = node.getBoundingClientRect();
    return box.width > 0 && box.height > 0;
  });
}

async function waitFor(selector, timeout = 2500) {
  const started = Date.now();
  while (Date.now() - started < timeout) {
    const found = visible(selector);
    if (found) return found;
    await sleep(100);
  }
  return null;
}

function measure() {
  if (!element) return (rect.value = null);
  const box = element.getBoundingClientRect();
  rect.value = { top: box.top - 6, left: box.left - 6, width: box.width + 12, height: box.height + 12 };
}

let frame = 0;
const follow = () => {
  cancelAnimationFrame(frame);
  frame = requestAnimationFrame(measure);
};

function finish() {
  tourState.clear();
  showing.value = false;
  topic.value = null;
  element = null;
  window.removeEventListener('scroll', follow, true);
  window.removeEventListener('resize', follow);
}

async function show() {
  const state = tourState.read();
  if (!state) return finish();
  topic.value = topics.find((t) => t.id === state.id);
  index.value = state.step;
  if (!topic.value || !step.value) return finish();

  if (step.value.on && !step.value.on.test(window.location.pathname)) {
    if (index.value === 0 && topic.value.visit) return Turbo.visit(topic.value.visit);
    return finish();
  }

  const wait = step.value.optional ? 300 : 2500;
  element = step.value.target ? await waitFor(`[data-guide="${step.value.target}"]`, wait) : null;
  if (leaving) return;
  if (step.value.target && !element && step.value.optional) return move(1);

  element?.scrollIntoView({ block: 'center', behavior: 'smooth' });
  await sleep(element ? 350 : 0);
  measure();
  showing.value = true;
  // Sheets slide in; measure again once they've settled.
  [300, 800].forEach((ms) => setTimeout(follow, ms));
  window.addEventListener('scroll', follow, true);
  window.addEventListener('resize', follow);
}

async function move(by) {
  const state = tourState.read();
  if (!state) return finish();
  const next = state.step + by;
  if (next >= topic.value.steps.length || next < 0) return finish();

  const pressing = by > 0 && step.value?.click && element;
  tourState.write({ ...state, step: next });
  showing.value = false;
  if (pressing) {
    element.click();
    await sleep(500);
  }
  show();
}

function start(id) {
  listOpen.value = false;
  localStorage.setItem(SEEN, '1');
  nudge.value = false;
  tourState.write({ id, step: 0 });
  nextTick(show);
}

function openList() {
  listOpen.value = true;
  localStorage.setItem(SEEN, '1');
  nudge.value = false;
}

const bubble = computed(() => {
  const width = Math.min(320, window.innerWidth - 24);
  const left = (target) => Math.min(Math.max(target, 12), window.innerWidth - width - 12);
  if (!rect.value) return { width: `${width}px`, left: `${left((window.innerWidth - width) / 2)}px`, top: '35%' };

  const centre = left(rect.value.left + rect.value.width / 2 - width / 2);
  const below = rect.value.top + rect.value.height + 12;
  if (window.innerHeight - below > 170) return { width: `${width}px`, left: `${centre}px`, top: `${below}px` };
  if (rect.value.top > 170) return { width: `${width}px`, left: `${centre}px`, bottom: `${window.innerHeight - rect.value.top + 12}px` };
  // Too tall to sit beside: pin to the bottom of the screen.
  return { width: `${width}px`, left: `${left((window.innerWidth - width) / 2)}px`, bottom: '16px' };
});

const onLeave = () => {
  leaving = true;
  showing.value = false;
};

onMounted(() => {
  document.addEventListener('turbo:before-render', onLeave);
  window.addEventListener('onera:guide', openList);
  if (tourState.read()) show();
  else if (!localStorage.getItem(SEEN) && window.location.pathname === '/') nudge.value = true;
});
onBeforeUnmount(() => {
  document.removeEventListener('turbo:before-render', onLeave);
  window.removeEventListener('onera:guide', openList);
  window.removeEventListener('scroll', follow, true);
  window.removeEventListener('resize', follow);
});
</script>

<template>
  <span class="relative">
    <button
      type="button"
      class="press grid h-9 w-9 place-items-center rounded-full text-ink-600 transition hover:bg-ink-200/70"
      aria-label="Guide"
      title="Guide"
      @click="openList"
    >
      <AppIcon name="help" class="icon-lg" />
    </button>
    <span
      v-if="nudge"
      class="absolute right-0 top-11 z-40 flex w-56 items-start gap-2 rounded-xl bg-ink-900 px-3 py-2 text-xs leading-relaxed text-ink-50 shadow-lg"
    >
      <span class="flex-1">New here, or lost? Tap ? for a quick guide.</span>
      <button type="button" class="shrink-0 opacity-70" aria-label="Dismiss" @click="openList(); listOpen = false">
        <AppIcon name="x" class="icon-sm" />
      </button>
    </span>
  </span>

  <BottomSheet :open="listOpen" title="Guide" subtitle="Pick a topic and we'll show you around." @close="listOpen = false">
    <ul class="-mx-1 divide-y divide-ink-100">
      <li v-for="item in topics" :key="item.id">
        <button type="button" class="press flex w-full items-center gap-3 px-1 py-3 text-left" @click="start(item.id)">
          <span class="min-w-0 flex-1">
            <span class="block font-medium text-ink-900">{{ item.title }}</span>
            <span class="block text-sm text-ink-500">{{ item.blurb }}</span>
          </span>
          <span class="shrink-0 text-sm font-medium text-brand-600">Show me</span>
          <AppIcon name="chevron-right" class="shrink-0 text-ink-400" />
        </button>
      </li>
    </ul>
  </BottomSheet>

  <Teleport to="body">
    <div v-if="showing" class="pointer-events-none fixed inset-0 z-[90]" aria-live="polite">
      <div
        v-if="rect"
        class="fixed rounded-2xl ring-2 ring-brand-400 transition-all duration-200"
        :style="{
          top: `${rect.top}px`,
          left: `${rect.left}px`,
          width: `${rect.width}px`,
          height: `${rect.height}px`,
          boxShadow: '0 0 0 9999px rgba(10, 12, 16, 0.55)',
        }"
      />
      <div v-else class="fixed inset-0 bg-[rgba(10,12,16,0.55)]" />

      <div
        role="dialog"
        :aria-label="topic?.title"
        class="pointer-events-auto fixed rounded-2xl bg-surface p-4 text-ink-900 shadow-lift"
        :style="bubble"
      >
        <div class="flex items-start gap-3">
          <p class="min-w-0 flex-1 text-sm leading-relaxed">{{ step?.text }}</p>
          <button type="button" class="-mr-1 -mt-1 shrink-0 text-ink-400" aria-label="Close guide" @click="finish">
            <AppIcon name="x" />
          </button>
        </div>
        <div class="mt-3 flex items-center gap-2">
          <span class="flex-1 text-xs text-ink-500">{{ topic?.title }} · {{ index + 1 }} of {{ topic?.steps.length }}</span>
          <button v-if="index > 0 && !topic.steps[index - 1].click" type="button" class="btn-ghost btn-sm" @click="move(-1)">
            Back
          </button>
          <button type="button" class="btn-primary btn-sm" @click="move(1)">
            {{ last ? 'Done' : step?.click ? 'Open it' : 'Next' }}
          </button>
        </div>
      </div>
    </div>
  </Teleport>
</template>
