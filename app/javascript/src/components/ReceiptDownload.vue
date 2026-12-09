<script setup>
import { ref } from 'vue';
import AppIcon from './AppIcon.vue';

// Draws the payment as a receipt image in the browser and hands it over:
// through the share sheet where the device has one (so it can go straight to
// Photos or a chat), as a download otherwise. Nothing is generated or stored
// on the server.
const props = defineProps({
  receipt: { type: [Object, String], required: true },
});

const data = typeof props.receipt === 'string' ? JSON.parse(props.receipt) : props.receipt;
const busy = ref(false);

const W = 1080;
const PAD = 96;
const FONT = '-apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif';

function wrap(ctx, text, width) {
  const lines = [];
  for (const paragraph of String(text).split('\n')) {
    let line = '';
    for (const word of paragraph.split(' ')) {
      const next = line ? `${line} ${word}` : word;
      if (ctx.measureText(next).width > width && line) {
        lines.push(line);
        line = word;
      } else {
        line = next;
      }
    }
    lines.push(line);
  }
  return lines;
}

function rows(r) {
  return [
    ['Paid by', r.payer],
    ['Paid to', r.recipient],
    ['Date', r.settled_on],
    r.covers && ['For expenses dated', r.covers],
    r.method && ['How', r.method],
    ['Where', r.where],
  ].filter(Boolean);
}

function draw() {
  const lines = rows(data);
  const probe = document.createElement('canvas').getContext('2d');
  probe.font = `32px ${FONT}`;
  const noteLines = data.note ? wrap(probe, data.note, W - PAD * 2) : [];
  const height = 620 + lines.length * 76 + (noteLines.length ? 60 + noteLines.length * 46 : 0) + 170;

  const canvas = document.createElement('canvas');
  canvas.width = W;
  canvas.height = height;
  const ctx = canvas.getContext('2d');

  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, W, height);
  ctx.fillStyle = '#2563eb';
  ctx.fillRect(0, 0, W, 14);

  ctx.textBaseline = 'alphabetic';
  ctx.fillStyle = '#0f172a';
  ctx.font = `600 40px ${FONT}`;
  ctx.fillText('Onera', PAD, 140);
  ctx.fillStyle = '#64748b';
  ctx.font = `28px ${FONT}`;
  ctx.textAlign = 'right';
  ctx.fillText(`Payment receipt · ${data.reference}`, W - PAD, 140);
  ctx.textAlign = 'left';

  ctx.fillStyle = data.voided ? '#94a3b8' : '#0f172a';
  ctx.font = `700 104px ${FONT}`;
  ctx.fillText(data.amount, PAD, 330);
  if (data.voided) {
    ctx.fillStyle = '#dc2626';
    ctx.font = `600 36px ${FONT}`;
    ctx.fillText('VOIDED', PAD, 400);
  } else {
    ctx.fillStyle = '#475569';
    ctx.font = `36px ${FONT}`;
    ctx.fillText(`${data.payer} paid ${data.recipient}`, PAD, 400);
  }

  let y = 500;
  ctx.strokeStyle = '#e2e8f0';
  ctx.lineWidth = 2;
  for (const [label, value] of lines) {
    ctx.beginPath();
    ctx.moveTo(PAD, y - 50);
    ctx.lineTo(W - PAD, y - 50);
    ctx.stroke();
    ctx.fillStyle = '#64748b';
    ctx.font = `32px ${FONT}`;
    ctx.fillText(label, PAD, y);
    ctx.fillStyle = '#0f172a';
    ctx.font = `500 32px ${FONT}`;
    ctx.textAlign = 'right';
    ctx.fillText(value, W - PAD, y);
    ctx.textAlign = 'left';
    y += 76;
  }

  if (noteLines.length) {
    y += 30;
    ctx.fillStyle = '#334155';
    ctx.font = `32px ${FONT}`;
    for (const line of noteLines) {
      ctx.fillText(line, PAD, y);
      y += 46;
    }
  }

  ctx.fillStyle = '#94a3b8';
  ctx.font = `26px ${FONT}`;
  ctx.fillText(data.recorded, PAD, height - 90);

  return new Promise((resolve) => canvas.toBlob(resolve, 'image/png'));
}

async function download() {
  busy.value = true;
  try {
    const blob = await draw();
    const name = `onera-receipt-${data.reference}.png`;
    const file = new File([blob], name, { type: 'image/png' });

    if (navigator.canShare?.({ files: [file] })) {
      try {
        await navigator.share({ files: [file], title: `Receipt ${data.reference}` });
        return;
      } catch (error) {
        if (error?.name === 'AbortError') return;
      }
    }

    const url = URL.createObjectURL(blob);
    const link = Object.assign(document.createElement('a'), { href: url, download: name });
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <button type="button" class="btn-primary w-full" :disabled="busy" @click="download">
    <AppIcon name="download" />
    {{ busy ? 'Preparing…' : 'Download receipt' }}
  </button>
</template>
