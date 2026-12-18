import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import solidPlugin from '@solidjs/vite-plugin';
import { build } from 'vite';
import { describe, expect, it } from 'vitest';
import { vaeVisualEditor } from '../../src/plugin.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const pkgRoot = path.resolve(here, '..', '..');

describe('vaeVisualEditor Vite plugin', () => {
  it('configures apply=serve and enforce=pre', () => {
    const p = vaeVisualEditor();
    expect(p.apply).toBe('serve');
    expect(p.enforce).toBe('pre');
  });

  it('tags intrinsic JSX on transform and injects overlay entry in index.html & SolidStart client entry', () => {
    const p = vaeVisualEditor({ defaultOpen: true });
    (p.configResolved as (cfg: unknown) => void)({ root: path.join(pkgRoot, 'playground') });

    const code = `export function Box() {\n  return <div class="p-4"><span>Hi</span></div>;\n}\n`;
    const file = path.join(pkgRoot, 'playground', 'src', 'Box.tsx');
    const clientOut = (p.transform as Function).call({}, code, file, { ssr: false }) as { code: string };
    const ssrOut = (p.transform as Function).call({}, code, file, { ssr: true }) as { code: string };
    expect(clientOut.code).toContain('data-vae-source="src/Box.tsx:2:10"');
    // Hydration parity: SSR and client transforms produce identical data-vae-source attributes
    expect(ssrOut.code).toBe(clientOut.code);

    const startEntry = (p.transform as Function).call(
      {},
      'import { hydrate } from "@solidjs/web";',
      'virtual:solid-client-entry',
      { ssr: false },
    ) as { code: string };
    expect(startEntry.code).toContain("import '/@vae-vite/entry.js';");

    const htmlTags = (p.transformIndexHtml as Function)() as { attrs: { src: string } }[];
    expect(htmlTags[0].attrs.src).toBe('/@vae-vite/entry.js');
  });

  it('leaves zero data-vae-source or overlay footprint in vite production build', async () => {
    const outDir = fs.mkdtempSync(path.join(os.tmpdir(), 'vae-prod-build-'));
    try {
      await build({
        root: path.join(pkgRoot, 'playground'),
        logLevel: 'silent',
        plugins: [vaeVisualEditor({ defaultOpen: true, framework: 'solid' }), solidPlugin()],
        build: {
          outDir,
          emptyOutDir: true,
        },
      });
      const files = fs.readdirSync(outDir, { recursive: true }) as string[];
      const jsFiles = files.filter((f) => f.endsWith('.js') || f.endsWith('.html'));
      expect(jsFiles.length).toBeGreaterThan(0);
      for (const rel of jsFiles) {
        const txt = fs.readFileSync(path.join(outDir, rel), 'utf8');
        expect(txt).not.toContain('data-vae-source');
        expect(txt).not.toContain('/@vae-vite/entry.js');
      }
    } finally {
      fs.rmSync(outDir, { recursive: true, force: true });
    }
  }, 30000);
});
