import { describe, it, expect } from 'vitest';
import { createApp } from 'vue';
import { PAGE_DELIMITERS } from '@/lib/page_template';

// Mounted the way application.js mounts the page: over server-rendered HTML.
function mountPage(html) {
  const root = document.createElement('div');
  root.innerHTML = html;
  document.body.appendChild(root);
  const app = createApp({ data: () => ({ secret: 'leaked' }) });
  app.config.compilerOptions.delimiters = PAGE_DELIMITERS;
  app.mount(root);
  return root;
}

describe('the page template', () => {
  it('leaves braces someone typed as text', () => {
    const root = mountPage('<p>{{ secret }} {{ 7 * 7 }}</p>');
    expect(root.textContent).toBe('{{ secret }} {{ 7 * 7 }}');
  });

  it('shows the new delimiters, typed and escaped by the server, as text too', () => {
    const root = mountPage('<p>&lt;%= secret %&gt;</p>');
    expect(root.textContent).toBe('<%= secret %>');
  });
});
