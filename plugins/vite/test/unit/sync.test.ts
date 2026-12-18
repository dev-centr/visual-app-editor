import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { DiskSyncEngine } from '../../src/sync.js';

let tmpRoot: string;

beforeEach(() => {
  tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'vae-sync-'));
  fs.writeFileSync(
    path.join(tmpRoot, 'package.json'),
    JSON.stringify({
      name: 'demo-solid-app',
      dependencies: { 'solid-js': '^2.0.5', '@solidjs/web': '^2.0.5' },
      devDependencies: { tailwindcss: '^4.0.0' },
    }),
  );
  fs.mkdirSync(path.join(tmpRoot, 'src', 'components'), { recursive: true });
  fs.writeFileSync(
    path.join(tmpRoot, 'src', 'components', 'Pill.tsx'),
    'export function Pill(props: { text: string; tone?: string }) {\n  return <span class="px-2 py-1">{props.text}</span>;\n}\n',
  );
  fs.writeFileSync(
    path.join(tmpRoot, 'src', 'App.tsx'),
    `import { Pill } from './components/Pill.js';\n\nexport default function App() {\n  return (\n    <main class="p-4 flex flex-row">\n      <h1 class="text-xl">Hello Solid</h1>\n      <Pill text="Beta" />\n    </main>\n  );\n}\n`,
  );
});

afterEach(() => {
  fs.rmSync(tmpRoot, { recursive: true, force: true });
});

describe('DiskSyncEngine', () => {
  it('auto-detects SolidJS + Tailwind and rejects path traversal', () => {
    const sync = new DiskSyncEngine({ root: tmpRoot });
    expect(sync.framework).toBe('solid');
    expect(sync.usesTailwind).toBe(true);
    expect(() => sync.resolveSafePath('../outside.tsx')).toThrow(/outside project root/);
    expect(() => sync.resolveSafePath('node_modules/pkg/index.tsx')).toThrow(/protected path/);
  });

  it('inspects by file:line:col, applies AST edits, and supports undo/redo', async () => {
    const sync = new DiskSyncEngine({ root: tmpRoot });
    const insp = sync.inspect('src/App.tsx', 6, 7);
    expect(insp.info.node.type).toBe('h1');
    expect(insp.info.node.text).toBe('Hello Solid');

    const editRes = await sync.applyEdit({
      file: 'src/App.tsx',
      line: 6,
      col: 7,
      baseHash: insp.hash,
      op: { op: 'setText', path: insp.info.node.path, value: 'Edited Heading' },
    });
    expect(editRes.ok).toBe(true);
    if (!editRes.ok) throw new Error('expected ok');
    expect(fs.readFileSync(path.join(tmpRoot, 'src', 'App.tsx'), 'utf8')).toContain('Edited Heading');
    expect(editRes.canUndo).toBe(true);

    const undoRes = await sync.undo({
      file: 'src/App.tsx',
      baseHash: editRes.hash,
      line: 6,
      col: 7,
    });
    expect(undoRes.ok).toBe(true);
    if (!undoRes.ok) throw new Error('expected ok');
    expect(fs.readFileSync(path.join(tmpRoot, 'src', 'App.tsx'), 'utf8')).toContain('Hello Solid');
    expect(undoRes.canRedo).toBe(true);

    const redoRes = await sync.redo({
      file: 'src/App.tsx',
      baseHash: undoRes.hash,
      line: 6,
      col: 7,
    });
    expect(redoRes.ok).toBe(true);
    expect(fs.readFileSync(path.join(tmpRoot, 'src', 'App.tsx'), 'utf8')).toContain('Edited Heading');
  });

  it('rejects edits with conflict=true when an AI agent modifies the file on disk first', async () => {
    const sync = new DiskSyncEngine({ root: tmpRoot });
    const insp = sync.inspect('src/App.tsx', 6, 7);

    // Simulate concurrent AI coding agent edit on disk
    const appPath = path.join(tmpRoot, 'src', 'App.tsx');
    const external = fs.readFileSync(appPath, 'utf8').replace('Hello Solid', 'AI Agent Title');
    fs.writeFileSync(appPath, external, 'utf8');

    const status = sync.consumeSelfWrite(appPath);
    expect(status?.isExternal).toBe(true);

    const res = await sync.applyEdit({
      file: 'src/App.tsx',
      line: 6,
      col: 7,
      baseHash: insp.hash,
      op: { op: 'setText', path: insp.info.node.path, value: 'Stale Browser Edit' },
    });
    expect(res.ok).toBe(false);
    if (res.ok || !res.conflict) throw new Error('expected conflict');
    expect(res.conflict).toBe(true);
    expect(fs.readFileSync(appPath, 'utf8')).toContain('AI Agent Title');
  });

  it('builds a component palette including scanned project components', () => {
    const sync = new DiskSyncEngine({ root: tmpRoot });
    const palette = sync.getPalette();
    expect(palette.items.map((i) => i.class)).toContain('Pill');
    expect(palette.items.map((i) => i.class)).toContain('Show');
    expect(palette.items.map((i) => i.class)).toContain('div');
  });
});
