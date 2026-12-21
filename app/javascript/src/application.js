import * as Turbo from '@hotwired/turbo';
import { createApp } from 'vue';
import http from '@/lib/http';
import { startRevealObserver } from '@/lib/reveal';
import { applyTheme, watchSystemTheme } from '@/lib/theme';
import { formatMoney, formatMinor } from '@/lib/money';
import { PAGE_DELIMITERS } from '@/lib/page_template';

// Mirrors the Rails-monolith pattern: one Vue app mounted over the server
// rendered layout, with components dropped into HAML as custom elements.
// Vue enhances islands of interactivity; it never owns routing or data.
const modules = import.meta.glob('@/components/**/*.vue', { eager: true });

// A fresh app per visit: Turbo replaces the DOM the previous one was mounted
// on, so reusing it would leave the new markup uncontrolled.
function createRoot() {
  const app = createApp({
    name: 'OneraRoot',
    data() {
      return { userMenuOpen: false, mobileNavOpen: false };
    },
    methods: {
      closeMenus() {
        this.userMenuOpen = false;
        this.mobileNavOpen = false;
      },
      // For handlers written in the page itself, which cannot reach window.
      visit(path) {
        Turbo.visit(path);
      },
    },
  });

  app.config.compilerOptions.delimiters = PAGE_DELIMITERS;

  for (const [path, module] of Object.entries(modules)) {
    const name = path.split('/').pop().replace(/\.vue$/, '');
    app.component(name, module.default);
  }

  app.config.globalProperties.$http = http;
  app.config.globalProperties.$formatMoney = formatMoney;
  app.config.globalProperties.$formatMinor = formatMinor;

  return app;
}

applyTheme();
watchSystemTheme();

// Turbo swaps the body instead of reloading the document, which is what makes
// navigation feel like an app rather than a series of page loads. Everything
// that used to run once on DOMContentLoaded now runs on every render.
//
// Deliberately no unmount: Turbo has already discarded the nodes the previous
// app was mounted on by the time a new page renders, and asking Vue to tidy
// up DOM that no longer exists throws part-way through and leaves the page
// blank. The orphaned instance goes with the markup it was attached to.
function mountIfNeeded() {
  const root = document.querySelector('#vue');
  // Marked on the element itself: the element is replaced with the page, so
  // the flag cannot outlive what it describes.
  if (!root) return;
  if (root.dataset.mounted === 'true') {
    // A page restored by the back gesture is Turbo's snapshot: the markup Vue
    // rendered, with no app behind it. Fetch it again so it works.
    if (!root.__vue_app__ && !document.documentElement.hasAttribute('data-turbo-preview')) {
      Turbo.visit(window.location.href, { action: 'replace' });
    }
    return;
  }

  root.dataset.mounted = 'true';
  createRoot().mount(root);
  startRevealObserver();
}

// turbo:load covers ordinary visits. A form that comes back 4xx renders
// through turbo:render without a load event, and that page was left inert -
// which is how a rejected sign-in ended up as a blank screen.
document.addEventListener('turbo:load', mountIfNeeded);
document.addEventListener('turbo:render', mountIfNeeded);
document.addEventListener('DOMContentLoaded', mountIfNeeded);

// Registered for one reason: Chrome will not offer to install a site without
// one. It caches only Vite's content-hashed assets - see public/service-worker.js.
if ('serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/service-worker.js').catch(() => {
      // Blocked by settings, or unsupported. The app works the same without it;
      // the only loss is the install prompt.
    });
  });
}

// Feedback at a hundred milliseconds rather than five hundred. A visit to this
// app spends most of its time waiting on the network - measured at ~700ms on
// the deployed instance - and the default delay meant half a second of nothing
// at all before the bar appeared. Under 100ms is genuinely instant and shows
// nothing; past it, something should move.
Turbo.setProgressBarDelay(100);

// The tapped thing responds now, not when the page arrives. Turbo emits
// turbo:click the moment a link is followed, which is 700ms before the new
// page exists.
document.addEventListener('turbo:click', (event) => {
  const link = event.target.closest('a');
  if (link) link.classList.add('is-navigating');
});

// Cleared once the new page is actually here. Not on turbo:visit, which fires
// two milliseconds after the click and took the mark straight back off again.
const clearNavigating = () => {
  document.querySelectorAll('.is-navigating').forEach((el) => el.classList.remove('is-navigating'));
};
document.addEventListener('turbo:load', clearNavigating);
document.addEventListener('turbo:render', clearNavigating);
// A visit that is cancelled or fails leaves the mark on otherwise.
document.addEventListener('turbo:before-cache', clearNavigating);
document.addEventListener('turbo:fetch-request-error', clearNavigating);

Turbo.start();

window.Onera = { http, Turbo };
