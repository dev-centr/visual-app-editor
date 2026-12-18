import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import solidPlugin from '@solidjs/vite-plugin';
import { chromium, type Browser, type Page } from 'playwright';
import { createServer, type ViteDevServer } from 'vite';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { vaeVisualEditor } from '../../src/plugin.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const pkgRoot = path.resolve(here, '..', '..');
const playgroundSrc = path.join(pkgRoot, 'playground');

function copyDir(src: string, dest: string) {
  fs.mkdirSync(dest, { recursive: true });
  for (const entry of fs.readdirSync(src, { withFileTypes: true })) {
    if (entry.name === 'node_modules' || entry.name === 'dist' || entry.name === '.vite') continue;
    const s = path.join(src, entry.name);
    const d = path.join(dest, entry.name);
    if (entry.isDirectory()) copyDir(s, d);
    else fs.copyFileSync(s, d);
  }
}

function linkNodeModules(targetRoot: string) {
  const nmDest = path.join(targetRoot, 'node_modules');
  if (!fs.existsSync(nmDest)) {
    fs.symlinkSync(path.join(pkgRoot, 'node_modules'), nmDest, 'junction');
  }
}

function resolveChromiumExecutable(): string | undefined {
  const defaultExe = chromium.executablePath();
  if (defaultExe && fs.existsSync(defaultExe)) return defaultExe;
  const cacheRoot =
    process.env.PLAYWRIGHT_BROWSERS_PATH ||
    (process.platform === 'win32'
      ? path.join(process.env.LOCALAPPDATA ?? '', 'ms-playwright')
      : path.join(os.homedir(), '.cache', 'ms-playwright'));
  if (!cacheRoot || !fs.existsSync(cacheRoot)) return undefined;
  const dirs = fs
    .readdirSync(cacheRoot)
    .filter((d) => d.startsWith('chromium-') || d.startsWith('chromium_headless_shell-'))
    .sort((a, b) => {
      const aFull = a.startsWith('chromium-') ? 1 : 0;
      const bFull = b.startsWith('chromium-') ? 1 : 0;
      if (aFull !== bFull) return bFull - aFull;
      return b.localeCompare(a);
    });
  for (const d of dirs) {
    const candidates = [
      path.join(cacheRoot, d, 'chrome-win64', 'chrome.exe'),
      path.join(cacheRoot, d, 'chrome-headless-shell-win64', 'chrome-headless-shell.exe'),
      path.join(cacheRoot, d, 'chrome-linux', 'chrome'),
      path.join(cacheRoot, d, 'chrome-headless-shell-linux', 'chrome-headless-shell'),
    ];
    for (const c of candidates) {
      if (fs.existsSync(c)) return c;
    }
  }
  return undefined;
}

describe('Playwright E2E: SolidJS 2.0 Vite Visual Editor', () => {
  let browser: Browser;
  let server: ViteDevServer;
  let tmpRoot: string;
  let baseUrl: string;

  beforeAll(async () => {
    tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'vae-e2e-'));
    copyDir(playgroundSrc, tmpRoot);
    fs.writeFileSync(
      path.join(tmpRoot, 'package.json'),
      JSON.stringify({
        name: 'vae-e2e-playground',
        type: 'module',
        dependencies: { 'solid-js': '^2.0.5', '@solidjs/web': '^2.0.5' },
      }),
    );
    linkNodeModules(tmpRoot);

    server = await createServer({
      root: tmpRoot,
      configFile: false,
      logLevel: 'silent',
      plugins: [vaeVisualEditor({ defaultOpen: true, framework: 'solid' }), solidPlugin()],
      server: { port: 0, host: '127.0.0.1' },
    });
    await server.listen();
    const addr = server.httpServer?.address();
    if (!addr || typeof addr === 'string') throw new Error('Failed to bind dev server port');
    baseUrl = `http://127.0.0.1:${addr.port}`;

    const executablePath = resolveChromiumExecutable();
    browser = await chromium.launch({ headless: true, ...(executablePath ? { executablePath } : {}) });
  }, 60000);

  afterAll(async () => {
    await browser?.close();
    await server?.close();
    if (tmpRoot) fs.rmSync(tmpRoot, { recursive: true, force: true });
  });

  async function openCleanPage(withWebMcpStub = false): Promise<{ page: Page; errors: string[] }> {
    const context = await browser.newContext({ viewport: { width: 1680, height: 900 } });
    if (withWebMcpStub) {
      await context.addInitScript(() => {
        const tools = new Map<string, any>();
        (window as any).__WEBMCP_TOOLS__ = tools;
        (document as any).modelContext = {
          registerTool(tool: any) {
            tools.set(tool.name, tool);
            return () => tools.delete(tool.name);
          },
          unregisterTool(name: string) {
            tools.delete(name);
          },
        };
      });
    }
    const page = await context.newPage();
    await page.route('**/favicon.ico', (route) => route.fulfill({ status: 204, body: '' }));
    const errors: string[] = [];
    page.on('pageerror', (err) => errors.push(err.message));
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    await page.goto(baseUrl, { waitUntil: 'domcontentloaded' });
    await page.locator('vae-visual-editor-host [data-vae-ui="dock"]').waitFor({ state: 'visible', timeout: 20000 });
    return { page, errors };
  }

  it('mounts Shadow-DOM overlay, inspects elements, edits text/classes/styles, inserts/dups/deletes, and syncs undo/redo', async () => {
    const { page, errors } = await openCleanPage();
    try {
      // 1. Source tagging & Shadow-DOM verification
      const heroAttr = await page.getAttribute('[data-testid="hero-title"]', 'data-vae-source');
      expect(heroAttr).toMatch(/^src\/App\.tsx:\d+:\d+$/);

      // 2. Click hero heading on canvas -> Inspector opens with its text
      await page.click('[data-testid="hero-title"]');
      const textInput = page.locator('vae-visual-editor-host').locator('[data-vae-input="text"]');
      await textInput.waitFor({ state: 'visible' });
      expect(await textInput.inputValue()).toBe('SolidJS Local Visual Studio');

      // 3. Edit text visually -> writes to disk & HMR updates DOM
      await textInput.fill('Visual Studio Live');
      await page.locator('vae-visual-editor-host').locator('[data-vae-action="apply-text"]').click();

      await page.waitForFunction(
        () => document.querySelector('[data-testid="hero-title"]')?.textContent?.trim() === 'Visual Studio Live',
      );
      const appFile = path.join(tmpRoot, 'src', 'App.tsx');
      expect(fs.readFileSync(appFile, 'utf8')).toContain('Visual Studio Live');

      // 4. Add conflicting Tailwind class (`text-2xl` replaces `text-3xl`)
      const classInput = page.locator('vae-visual-editor-host').locator('[data-vae-input="add-class"]');
      await classInput.fill('text-2xl');
      await page.locator('vae-visual-editor-host').locator('[data-vae-action="add-class"]').click();
      await page.waitForFunction(() =>
        document.querySelector('[data-testid="hero-title"]')?.classList.contains('text-2xl'),
      );
      const afterClass = fs.readFileSync(appFile, 'utf8');
      expect(afterClass).toContain('text-2xl');
      expect(afterClass).not.toContain('text-3xl');

      // 5. Switch to Inline CSS tab and set color
      await page.locator('vae-visual-editor-host').getByRole('button', { name: 'Inline CSS' }).click();
      await page.locator('vae-visual-editor-host').locator('[data-vae-input="style-key"]').fill('color');
      await page.locator('vae-visual-editor-host').locator('[data-vae-input="style-value"]').fill('#1d4ed8');
      await page.locator('vae-visual-editor-host').locator('[data-vae-action="set-style"]').click();
      await page.waitForFunction(() => {
        const el = document.querySelector('[data-testid="hero-title"]') as HTMLElement | null;
        return Boolean(el && el.style.color);
      });
      expect(fs.readFileSync(appFile, 'utf8')).toContain('color: "#1d4ed8"');

      // 6. Undo reverts color edit on disk
      await page.locator('vae-visual-editor-host').locator('[data-vae-action="undo"]').click();
      await page.waitForFunction(() => {
        const el = document.querySelector('[data-testid="hero-title"]') as HTMLElement | null;
        return Boolean(el && !el.style.color);
      });
      expect(fs.readFileSync(appFile, 'utf8')).not.toContain('#1d4ed8');

      // 7. Redo reapplies color edit
      await page.locator('vae-visual-editor-host').locator('[data-vae-action="redo"]').click();
      await page.waitForFunction(() => {
        const el = document.querySelector('[data-testid="hero-title"]') as HTMLElement | null;
        return Boolean(el && el.style.color);
      });
      expect(fs.readFileSync(appFile, 'utf8')).toContain('#1d4ed8');

      // 8. Insert child from Palette into header, then Delete via quickbar
      await page.click('[data-testid="hero-subtitle"]');
      await page.locator('vae-visual-editor-host').locator('[data-vae-action="toggle-left"]').click();
      await page.locator('vae-visual-editor-host').getByRole('button', { name: 'Insert', exact: true }).click();
      await page.locator('vae-visual-editor-host').getByRole('button', { name: 'after', exact: true }).click();
      await page.locator('vae-visual-editor-host').locator('[data-vae-insert="span"]').click();

      await page.waitForFunction(() => document.body.textContent?.includes('Inline text'));
      expect(fs.readFileSync(appFile, 'utf8')).toContain('<span>Inline text</span>');

      // Select newly inserted span and delete it via quickbar
      const spanCoord = await page.evaluate(() => {
        const spans = Array.from(document.querySelectorAll('span[data-vae-source]'));
        const hit = spans.find((s) => s.textContent?.trim() === 'Inline text');
        return hit?.getAttribute('data-vae-source') ?? null;
      });
      expect(spanCoord).toBeTruthy();
      await page.click(`[data-vae-source="${spanCoord}"]`);
      await page.locator('vae-visual-editor-host').locator('[data-vae-ui="quickbar"]').getByRole('button', { name: 'Del' }).click();
      await page.waitForFunction(() => !document.body.textContent?.includes('Inline text'));
      expect(fs.readFileSync(appFile, 'utf8')).not.toContain('<span>Inline text</span>');

      // 9. Cross-file component click (`StatusBadge.tsx`)
      await page.locator('[data-testid="status-badge"]').first().click();
      await page.locator('vae-visual-editor-host').getByRole('button', { name: 'Source' }).click();
      const sourceText = await page.locator('vae-visual-editor-host').locator('[data-vae-ui="source-preview"]').textContent();
      expect(sourceText).toContain('src/components/StatusBadge.tsx');

      // 10. AI Agent Coexistence: external disk edit updates UI & stale hash returns conflict
      const beforeExternal = fs.readFileSync(appFile, 'utf8');
      fs.writeFileSync(appFile, beforeExternal.replace('Visual Studio Live', 'Edited By AI Agent'), 'utf8');
      await page.waitForFunction(
        () => document.querySelector('[data-testid="hero-title"]')?.textContent?.trim() === 'Edited By AI Agent',
      );
      const [, conflictLine, conflictCol] = /^(.*):(\d+):(\d+)$/.exec(heroAttr!)!;
      const conflictResp = await page.evaluate(
        async ({ line, col }) => {
          const r = await fetch('/__vae/api/edit', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              file: 'src/App.tsx',
              line,
              col,
              baseHash: 'stale-hash-000',
              op: { op: 'setText', path: [0, 0], value: 'Overwrite Attempt' },
            }),
          });
          return r.json();
        },
        { line: Number(conflictLine), col: Number(conflictCol) },
      );
      expect(conflictResp.ok).toBe(false);
      expect(conflictResp.conflict).toBe(true);
      expect(fs.readFileSync(appFile, 'utf8')).toContain('Edited By AI Agent');

      expect(errors).toEqual([]);
    } finally {
      await page.context().close();
    }
  }, 60000);

  it('registers WebMCP document.modelContext tools with provenance and gates destructive agent edits', async () => {
    const { page, errors } = await openCleanPage(true);
    try {
      const toolNames = await page.evaluate(() => Array.from((window as any).__WEBMCP_TOOLS__.keys()));
      expect(toolNames).toEqual([
        'vae_get_state',
        'vae_list_elements',
        'vae_select_element',
        'vae_apply_edit',
      ]);

      const subtitleCoord = await page.getAttribute('[data-testid="hero-subtitle"]', 'data-vae-source');
      expect(subtitleCoord).toBeTruthy();

      // Non-destructive WebMCP agent edit succeeds with provenance: 'agent'
      const editOut = await page.evaluate(async (coord) => {
        const tool = (window as any).__WEBMCP_TOOLS__.get('vae_apply_edit');
        return tool.execute({
          source: coord,
          op: { op: 'setText', path: [], value: 'Updated via WebMCP Agent' },
        });
      }, subtitleCoord);
      expect(editOut.ok).toBe(true);
      expect(editOut.provenance).toBe('agent');
      await page.waitForFunction(
        () => document.querySelector('[data-testid="hero-subtitle"]')?.textContent?.trim() === 'Updated via WebMCP Agent',
      );

      // Destructive WebMCP removeNode pauses for human confirmation modal
      const pendingPromise = page.evaluate(async (coord) => {
        const tool = (window as any).__WEBMCP_TOOLS__.get('vae_apply_edit');
        return tool.execute({
          source: coord,
          op: { op: 'removeNode', path: [] },
        });
      }, subtitleCoord);

      const modal = page.locator('vae-visual-editor-host').locator('[data-vae-ui="confirm-modal"]');
      await modal.waitFor({ state: 'visible' });
      await modal.locator('[data-vae-confirm="cancel"]').click();

      const cancelledOut = await pendingPromise;
      expect(cancelledOut.ok).toBe(false);
      expect(cancelledOut.cancelled).toBe(true);

      expect(errors).toEqual([]);
    } finally {
      await page.context().close();
    }
  }, 45000);

  it('supports SolidStart SSR start mode with zero hydration mismatches', async () => {
    const ssrRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'vae-ssr-e2e-'));
    let ssrServer: ViteDevServer | undefined;
    try {
      fs.writeFileSync(
        path.join(ssrRoot, 'package.json'),
        JSON.stringify({
          name: 'vae-ssr-demo',
          type: 'module',
          dependencies: { 'solid-js': '^2.0.5', '@solidjs/web': '^2.0.5' },
        }),
      );
      linkNodeModules(ssrRoot);
      fs.mkdirSync(path.join(ssrRoot, 'src'), { recursive: true });
      fs.writeFileSync(
        path.join(ssrRoot, 'src', 'App.tsx'),
        `export default function App() {\n  return (\n    <main class="p-6">\n      <h1 data-testid="ssr-heading">SolidStart SSR Ready</h1>\n    </main>\n  );\n}\n`,
      );

      ssrServer = await createServer({
        root: ssrRoot,
        configFile: false,
        logLevel: 'silent',
        plugins: [
          vaeVisualEditor({ defaultOpen: true, framework: 'solid' }),
          solidPlugin({ start: true, ssr: true }),
        ],
        server: { port: 0, host: '127.0.0.1' },
      });
      await ssrServer.listen();
      const addr = ssrServer.httpServer?.address();
      if (!addr || typeof addr === 'string') throw new Error('Failed to bind SSR port');
      const ssrUrl = `http://127.0.0.1:${addr.port}`;

      // Verify raw SSR HTML carries deterministic data-vae-source before hydration
      const rawHtml = await (await fetch(ssrUrl)).text();
      expect(rawHtml).toContain('data-vae-source="src/App.tsx:');
      expect(rawHtml).toContain('SolidStart SSR Ready');

      const context = await browser.newContext({ viewport: { width: 1280, height: 800 } });
      const page = await context.newPage();
      await page.route('**/favicon.ico', (route) => route.fulfill({ status: 204, body: '' }));
      const errors: string[] = [];
      page.on('pageerror', (err) => errors.push(err.message));
      page.on('console', (msg) => {
        if (msg.type() === 'error') errors.push(msg.text());
      });

      await page.goto(ssrUrl, { waitUntil: 'domcontentloaded' });
      await page.locator('vae-visual-editor-host [data-vae-ui="dock"]').waitFor({ state: 'visible', timeout: 20000 });
      await page.click('[data-testid="ssr-heading"]');
      const textInput = page.locator('vae-visual-editor-host').locator('[data-vae-input="text"]');
      await textInput.waitFor({ state: 'visible' });
      expect(await textInput.inputValue()).toBe('SolidStart SSR Ready');
      expect(errors).toEqual([]);

      await context.close();
    } finally {
      await ssrServer?.close();
      fs.rmSync(ssrRoot, { recursive: true, force: true });
    }
  }, 60000);
});
