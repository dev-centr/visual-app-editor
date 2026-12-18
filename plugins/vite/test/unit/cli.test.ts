import { execFile } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { describe, expect, it } from 'vitest';

const execFileAsync = promisify(execFile);
const here = path.dirname(fileURLToPath(import.meta.url));
const pkgRoot = path.resolve(here, '..', '..');
const cliPath = path.join(pkgRoot, 'dist', 'cli.js');

describe('vae-vite CLI', () => {
  it('prints help and version cleanly', async () => {
    const { stdout: helpOut } = await execFileAsync(process.execPath, [cliPath, '--help'], {
      windowsHide: true,
    });
    expect(helpOut).toContain('vae-vite dev');
    expect(helpOut).toContain('vae-vite inspect');

    const { stdout: verOut } = await execFileAsync(process.execPath, [cliPath, '--version'], {
      windowsHide: true,
    });
    expect(verOut.trim()).toBe('0.1.1');
  });

  it('inspects playground App.tsx as JSON', async () => {
    const target = path.join(pkgRoot, 'playground', 'src', 'App.tsx');
    const { stdout } = await execFileAsync(process.execPath, [cliPath, 'inspect', target, '--json'], {
      windowsHide: true,
    });
    const pages = JSON.parse(stdout) as { name: string; root?: { type: string } }[];
    expect(pages[0].name).toBe('App');
    expect(pages[0].root?.type).toBe('main');
  });

  it('detects framework and Tailwind via init', async () => {
    const { stdout } = await execFileAsync(process.execPath, [cliPath, 'init', pkgRoot], {
      windowsHide: true,
    });
    expect(stdout).toContain('"framework": "solid"');
  });
});
