#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { pagesOf } from '@devcentr/vae-solid-adapter';
import { vaeVisualEditor } from './plugin.js';
import { DiskSyncEngine } from './sync.js';

const VERSION = '0.1.1';

function printHelp(): void {
  console.log(`vae-vite ${VERSION} — Standalone Vite visual editor for SolidJS 2.0, SolidStart & React

Usage:
  vae-vite dev [dir] [--port N] [--host H] [--open]
      Start Vite dev server with the visual editor overlay enabled.
  vae-vite init [dir] [--write]
      Detect Solid/React setup and print (or write) vite.config wiring.
  vae-vite inspect <file> [--json]
      Parse and print the component AST tree of a .tsx/.jsx file.
  vae-vite --help | --version
`);
}

function parseFlags(args: string[]): { positional: string[]; flags: Map<string, string | boolean> } {
  const positional: string[] = [];
  const flags = new Map<string, string | boolean>();
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a.startsWith('--')) {
      const eq = a.indexOf('=');
      if (eq >= 0) {
        flags.set(a.slice(2, eq), a.slice(eq + 1));
      } else {
        const next = args[i + 1];
        if (next && !next.startsWith('-')) {
          flags.set(a.slice(2), next);
          i++;
        } else {
          flags.set(a.slice(2), true);
        }
      }
    } else if (a === '-h') {
      flags.set('help', true);
    } else if (a === '-v') {
      flags.set('version', true);
    } else {
      positional.push(a);
    }
  }
  return { positional, flags };
}

async function cmdDev(dir: string, flags: Map<string, string | boolean>): Promise<void> {
  const root = path.resolve(dir);
  const { createServer } = await import('vite');
  const port = flags.has('port') ? Number(flags.get('port')) : undefined;
  const host = typeof flags.get('host') === 'string' ? String(flags.get('host')) : undefined;
  const open = Boolean(flags.get('open'));

  const server = await createServer({
    root,
    plugins: [vaeVisualEditor({ defaultOpen: true })],
    server: {
      ...(port ? { port } : {}),
      ...(host ? { host } : {}),
      ...(open ? { open: true } : {}),
    },
  });

  await server.listen();
  server.printUrls();
}

function cmdInit(dir: string, write: boolean): void {
  const root = path.resolve(dir);
  const sync = new DiskSyncEngine({ root });
  const cfgCandidates = ['vite.config.ts', 'vite.config.mts', 'vite.config.js', 'vite.config.mjs'];
  const existingCfg = cfgCandidates.map((f) => path.join(root, f)).find((p) => fs.existsSync(p));

  const info = {
    root,
    framework: sync.framework,
    usesTailwind: sync.usesTailwind,
    configFile: existingCfg ? path.relative(root, existingCfg) : null,
  };

  if (!write || !existingCfg) {
    console.log(JSON.stringify(info, null, 2));
    console.log(`\nAdd to ${existingCfg ?? 'vite.config.ts'}:
  import vaeVisualEditor from '@devcentr/vae-vite';
  // plugins: [vaeVisualEditor(), ...]`);
    return;
  }

  let text = fs.readFileSync(existingCfg, 'utf8');
  if (text.includes('@devcentr/vae-vite')) {
    console.log(`${path.basename(existingCfg)} already imports @devcentr/vae-vite.`);
    return;
  }
  text = `import vaeVisualEditor from '@devcentr/vae-vite';\n${text}`;
  text = text.replace(/plugins\s*:\s*\[/, 'plugins: [vaeVisualEditor(), ');
  fs.writeFileSync(existingCfg, text, 'utf8');
  console.log(`Updated ${existingCfg}`);
}

function cmdInspect(filePath: string, asJson: boolean): void {
  const abs = path.resolve(filePath);
  const source = fs.readFileSync(abs, 'utf8');
  const pages = pagesOf(path.basename(abs), source);
  if (asJson) {
    console.log(JSON.stringify(pages, null, 2));
    return;
  }
  for (const p of pages) {
    console.log(`Component ${p.name} (${p.file})`);
    const printNode = (n: NonNullable<typeof p.root>, depth = 0) => {
      const pad = '  '.repeat(depth);
      const loc = n.line ? ` @${n.line}:${n.col}` : '';
      const txt = n.text ? ` "${n.text}"` : '';
      console.log(`${pad}<${n.type}>${loc}${txt}`);
      for (const c of n.children) printNode(c, depth + 1);
    };
    if (p.root) printNode(p.root, 1);
  }
}

async function main(): Promise<void> {
  const { positional, flags } = parseFlags(process.argv.slice(2));
  if (flags.has('version')) {
    console.log(VERSION);
    return;
  }
  if (flags.has('help') || positional.length === 0) {
    printHelp();
    return;
  }

  const cmd = positional[0];
  switch (cmd) {
    case 'dev':
      await cmdDev(positional[1] ?? '.', flags);
      break;
    case 'init':
      cmdInit(positional[1] ?? '.', Boolean(flags.get('write')));
      break;
    case 'inspect':
      if (!positional[1]) {
        console.error('Error: inspect requires a <file> argument.');
        process.exitCode = 1;
        return;
      }
      cmdInspect(positional[1], Boolean(flags.get('json')));
      break;
    default:
      console.error(`Unknown command: ${cmd}`);
      printHelp();
      process.exitCode = 1;
  }
}

main().catch((err) => {
  console.error(err);
  process.exitCode = 1;
});
