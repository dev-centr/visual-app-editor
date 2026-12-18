import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import {
  applyEdit,
  applyEditAtLocation,
  computeDiffSummary,
  Decoder,
  encode,
  handle,
  injectSourceLocations,
  inspectAtLocation,
  loadToolkit,
  mergeClassTokens,
  pagesOf,
  scanProjectComponents,
} from '../src/index.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const file = 'CounterPage.tsx';
const src = fs.readFileSync(path.join(here, 'fixtures', file), 'utf8').replace(/\r\n/g, '\n');

describe('parse & inspect', () => {
  it('finds Solid components, control flow, and dynamic text flags', () => {
    const pages = pagesOf(file, src);
    expect(pages.map((p) => p.name)).toEqual(['StatusBadge', 'CounterPage']);

    const main = pages[1].root!;
    expect(main.type).toBe('main');
    expect(main.line).toBeGreaterThan(10);
    expect(main.col).toBeGreaterThan(1);
    expect(main.children.map((c) => c.type)).toEqual(['h1', 'p', 'StatusBadge', 'Show', 'ul', 'button']);
    expect(main.children[0].text).toBe('Solid Visual Editor');
    expect(main.children[0].isDynamicText).toBeUndefined();
    expect(main.children[1].text).toBe('Count:');
    expect(main.children[1].isDynamicText).toBe(true);
    // <For> callback child surfaced
    expect(main.children[4].children[0].children[0].type).toBe('li');
  });

  it('detects anonymous default export components (SolidStart routes)', () => {
    const routeSrc = `export default function () {\n  return <section class="p-4"><h1>Route</h1></section>;\n}\n`;
    const pages = pagesOf('src/routes/index.tsx', routeSrc);
    expect(pages).toHaveLength(1);
    expect(pages[0].name).toBe('Default');
    expect(pages[0].root?.type).toBe('section');

    const arrowRoute = `export default () => <div class="hero"><span>Hi</span></div>;\n`;
    const pages2 = pagesOf('src/routes/about.tsx', arrowRoute);
    expect(pages2).toHaveLength(1);
    expect(pages2[0].name).toBe('Default');
    expect(pages2[0].root?.type).toBe('div');
  });

  it('inspects any JSX node by 1-based line and col (including Show fallback and For items)', () => {
    const lines = src.split('\n');
    const liLine = lines.findIndex((l) => l.includes('<li ')) + 1;
    const liCol = lines[liLine - 1].indexOf('<li ') + 1;
    const info = inspectAtLocation(file, src, liLine, liCol);
    expect(info).toBeDefined();
    expect(info!.page).toBe('CounterPage');
    expect(info!.node.type).toBe('li');
    expect(info!.node.isDynamicText).toBe(true);
    expect(info!.ancestors.map((a) => a.type)).toEqual(['For', 'ul', 'main']);
  });
});

describe('source tagger', () => {
  it('injects deterministic data-vae-source onto intrinsic elements without shifting line numbers', () => {
    const res = injectSourceLocations(src, { file: 'src\\CounterPage.tsx' });
    expect(res.taggedCount).toBeGreaterThan(5);
    expect(res.map).not.toBeNull();
    // Line count preserved exactly
    expect(res.code.split('\n').length).toBe(src.split('\n').length);
    // Forward slashes normalized
    expect(res.code).toContain('data-vae-source="src/CounterPage.tsx:');
    // PascalCase components are not tagged directly
    expect(res.code).not.toContain('<StatusBadge data-vae-source');
    expect(res.code).not.toContain('<Show data-vae-source');
    // Idempotent second pass
    const second = injectSourceLocations(res.code, { file: 'src/CounterPage.tsx' });
    expect(second.taggedCount).toBe(0);
    expect(second.code).toBe(res.code);
  });

  it('skips document head/meta/script/svg-filter tags', () => {
    const doc = `export function Document() {\n  return (\n    <html><head><title>App</title><meta charset="utf-8" /></head><body><div>Hello</div></body></html>\n  );\n}\n`;
    const res = injectSourceLocations(doc, { file: 'src/Document.tsx' });
    expect(res.code).not.toContain('<html data-vae-source');
    expect(res.code).not.toContain('<head data-vae-source');
    expect(res.code).not.toContain('<title data-vae-source');
    expect(res.code).not.toContain('<meta data-vae-source');
    expect(res.code).toContain('<body data-vae-source="src/Document.tsx:');
    expect(res.code).toContain('<div data-vae-source="src/Document.tsx:');
  });
});

describe('tailwind class merger', () => {
  it('replaces conflicting utility classes while preserving responsive/state variants', () => {
    const merged = mergeClassTokens('p-4 flex flex-row md:flex-row hover:bg-blue-500 text-white', {
      add: ['p-6', 'flex-col', 'gap-4'],
      remove: ['text-white'],
    });
    expect(merged).toBe('p-6 flex flex-col md:flex-row hover:bg-blue-500 gap-4');
  });
});

describe('edits round-trip', () => {
  const tree = (s: string, page = 'CounterPage') => pagesOf(file, s).find((p) => p.name === page)!.root!;

  it('updates text, props, classes, styles, and Solid 2.0 array classes', () => {
    let s = applyEdit(file, src, 'CounterPage', { op: 'setText', path: [0], value: 'Updated Title' });
    expect(tree(s).children[0].text).toBe('Updated Title');

    s = applyEdit(file, s, 'CounterPage', {
      op: 'updateClassTokens',
      path: [0],
      add: ['text-3xl', 'tracking-tight'],
      remove: ['text-white'],
    });
    expect(s).toContain('class="text-3xl font-bold tracking-tight"');

    s = applyEdit(file, s, 'CounterPage', {
      op: 'updateStyleProps',
      path: [],
      set: { 'background-color': '#1d2428', padding: '24px' },
    });
    expect(s).toContain('style={{ "background-color": "#1d2428", padding: "24px" }}');

    s = applyEdit(file, s, 'CounterPage', {
      op: 'setArgument',
      path: [2],
      name: 'tone',
      value: "'muted'",
    });
    expect(s).toContain('<StatusBadge label="Live" tone="muted" />');
  });

  it('preserves reactive objects inside Solid 2.0 array class props', () => {
    const arrSrc = `export function Card() {\n  const active = () => true;\n  return <div class={["p-4 rounded", { active: active() }]}>Card</div>;\n}\n`;
    const out = applyEdit('Card.tsx', arrSrc, 'Card', {
      op: 'updateClassTokens',
      path: [],
      add: ['p-6', 'shadow-sm'],
    });
    expect(out).toContain('class={["p-6 rounded shadow-sm", { active: active() }]}');
  });

  it('edits by 1-based line:col even inside Show fallback or helper nodes', () => {
    const lines = src.split('\n');
    const h1Line = lines.findIndex((l) => l.includes('<h1 ')) + 1;
    const h1Col = lines[h1Line - 1].indexOf('<h1 ') + 1;

    let s = applyEditAtLocation(file, src, { line: h1Line, col: h1Col }, {
      op: 'insertSibling',
      path: [],
      snippet: '<span class="badge">New</span>',
      position: 'after',
    });
    expect(s).toContain('<span class="badge">New</span>');

    const diff = computeDiffSummary(src, s);
    expect(diff.after).toContain('<span class="badge">New</span>');

    s = applyEditAtLocation(file, s, { line: h1Line, col: h1Col }, {
      op: 'duplicateNode',
      path: [],
    });
    expect(s.match(/Solid Visual Editor/g)?.length).toBe(2);
  });

  it('supports insertChild, wrapNode, moveInList, removeNode, CRLF, and syntax rollback', () => {
    let s = applyEdit(file, src, 'CounterPage', {
      op: 'insertChild',
      path: [],
      snippet: '<footer>Done</footer>',
    });
    expect(tree(s).children.at(-1)?.type).toBe('footer');

    s = applyEdit(file, s, 'CounterPage', { op: 'moveInList', path: [6], delta: -1 });
    expect(tree(s).children[5].type).toBe('footer');

    s = applyEdit(file, s, 'CounterPage', { op: 'wrapNode', path: [5], wrapper: 'section' });
    expect(tree(s).children[5].type).toBe('section');
    expect(tree(s).children[5].children[0].type).toBe('footer');

    s = applyEdit(file, s, 'CounterPage', { op: 'removeNode', path: [5] });
    expect(s).toBe(src);

    const crlf = src.replace(/\r?\n/g, '\r\n');
    const crlfOut = applyEdit(file, crlf, 'CounterPage', {
      op: 'insertChild',
      path: [],
      snippet: '<p>CRLF</p>',
    });
    expect(crlfOut.replace(/\r\n/g, '')).not.toContain('\n');

    expect(() =>
      applyEdit(file, src, 'CounterPage', { op: 'insertChild', path: [], snippet: '<div>' }),
    ).toThrow(/break/);
  });
});

describe('toolkits & project scanning', () => {
  it('serves solid-dom, solid-flow, solid-router, introspects packages, and scans project components', () => {
    const dom = loadToolkit({ id: 'solid-dom', name: 'DOM', package: 'solid-dom', import: 'solid-js', adapter: 'solid' });
    expect(dom.widgets.find((w) => w.class === 'label')?.params.map((p) => p.name)).toContain('for');

    const flow = loadToolkit({ id: 'solid-flow', name: 'Flow', package: 'solid-js', import: 'solid-js', adapter: 'solid' });
    expect(flow.widgets.map((w) => w.class)).toContain('Loading');

    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'vae-solid-'));
    try {
      const pkg = path.join(root, 'node_modules', '@demo', 'solid-ui');
      fs.mkdirSync(pkg, { recursive: true });
      fs.writeFileSync(path.join(pkg, 'package.json'), JSON.stringify({ name: '@demo/solid-ui', types: 'index.d.ts' }));
      fs.writeFileSync(
        path.join(pkg, 'index.d.ts'),
        '/** A Solid button. */\nexport declare function ActionButton(props: { label: string; variant?: "primary" | "ghost" }): unknown;\n',
      );
      const ext = loadToolkit(
        { id: 'demo', name: 'Demo', package: '@demo/solid-ui', import: '@demo/solid-ui', adapter: 'solid' },
        root,
      );
      expect(ext.source).toBe('introspected');
      expect(ext.widgets[0].class).toBe('ActionButton');
      expect(ext.widgets[0].params.map((p) => p.name)).toEqual(['label', 'variant']);

      const compDir = path.join(root, 'src', 'components');
      fs.mkdirSync(compDir, { recursive: true });
      fs.writeFileSync(path.join(compDir, 'CounterPage.tsx'), src);
      const scanned = scanProjectComponents(root);
      expect(scanned.map((s) => s.class)).toContain('StatusBadge');
      expect(scanned.find((s) => s.class === 'StatusBadge')?.params.map((p) => p.name)).toEqual(['label', 'tone']);
    } finally {
      fs.rmSync(root, { recursive: true, force: true });
    }
  });
});

describe('rpc', () => {
  it('handles adapter methods in process', () => {
    const info = handle({ jsonrpc: '2.0', id: 1, method: 'adapter/info' }) as { result: { id: string } };
    expect(info.result.id).toBe('solid');
    const err = handle({
      jsonrpc: '2.0',
      id: 2,
      method: 'adapter/applyEdit',
      params: { path: file, source: src, page: 'Missing', op: { op: 'removeNode', path: [0] } },
    }) as { error: { code: number } };
    expect(err.error.code).toBe(-32020);
  });

  it('speaks framed JSON-RPC over stdio', async () => {
    const child = spawn(process.execPath, [path.join(here, '..', 'dist', 'cli.js')], {
      stdio: ['pipe', 'pipe', 'inherit'],
      windowsHide: true,
    });
    const dec = new Decoder();
    const got = new Promise<any>((resolve) =>
      child.stdout.on('data', (c: Buffer) => {
        const m = dec.push(c);
        if (m.length) resolve(m[0]);
      }),
    );
    child.stdin.write(encode({ jsonrpc: '2.0', id: 7, method: 'adapter/pages', params: { path: file, source: src } }));
    const res = await got;
    child.kill();
    expect(res.id).toBe(7);
    expect(res.result.map((p: any) => p.name)).toEqual(['StatusBadge', 'CounterPage']);
  });
});
