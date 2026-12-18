import fs from 'node:fs';
import type { IncomingMessage, ServerResponse } from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { injectSourceLocations, pagesOf } from '@devcentr/vae-solid-adapter';
import type { Plugin, ViteDevServer } from 'vite';
import { DiskSyncEngine } from './sync.js';
import type { EditRequest, UndoRedoRequest, VaeViteOptions } from './types.js';

const VIRTUAL_ENTRY_ID = '\0vae-vite:entry.js';
const VIRTUAL_OVERLAY_ID = '\0vae-vite:overlay.js';

const here = path.dirname(fileURLToPath(import.meta.url));

function resolveOverlayBundlePath(): string {
  const candidates = [
    path.resolve(here, 'overlay.js'),
    path.resolve(here, '..', 'dist', 'overlay.js'),
  ];
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  throw new Error(
    `Built overlay bundle not found (checked ${candidates.join(', ')}). Run "pnpm build:overlay" in plugins/vite.`,
  );
}

function cleanBasePath(raw?: string): string {
  const s = (raw ?? '/__vae').trim();
  if (!s || s === '/') return '/__vae';
  return '/' + s.replace(/^\/+|\/+$/g, '');
}

function readJsonBody(req: IncomingMessage): Promise<Record<string, unknown>> {
  return new Promise((resolve, reject) => {
    const chunks: Buffer[] = [];
    let total = 0;
    req.on('data', (chunk: Buffer) => {
      total += chunk.length;
      if (total > 2 * 1024 * 1024) {
        reject(new Error('Request body too large'));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      try {
        const text = Buffer.concat(chunks).toString('utf8');
        resolve(text ? (JSON.parse(text) as Record<string, unknown>) : {});
      } catch (e) {
        reject(e);
      }
    });
    req.on('error', reject);
  });
}

function sendJson(res: ServerResponse, status: number, payload: unknown): void {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.end(JSON.stringify(payload));
}

function isSameOriginMutation(req: IncomingMessage): boolean {
  const origin = req.headers.origin;
  if (!origin) return true; // non-browser callers (CLI, curl, tests)
  try {
    const u = new URL(origin);
    const host = req.headers.host?.split(':')[0];
    if (u.hostname === 'localhost' || u.hostname === '127.0.0.1' || u.hostname === '::1') return true;
    if (host && u.hostname === host) return true;
  } catch {
    return false;
  }
  return false;
}

export function vaeVisualEditor(options: VaeViteOptions = {}): Plugin {
  const enabled = options.enabled ?? true;
  const basePath = cleanBasePath(options.basePath);
  const extensions = new Set((options.extensions ?? ['.tsx', '.jsx']).map((e) => e.toLowerCase()));
  const excludeDirs = new Set(options.exclude ?? ['node_modules', 'dist', '.git']);

  let root = process.cwd();
  let sync: DiskSyncEngine;
  let watcherBound = false;

  const isEligibleSource = (id: string): boolean => {
    const [filepath, query] = id.split('?');
    if (query && /(?:^|&)(?:raw|inline|url|worker)(?:=|&|$)/.test(query)) return false;
    const ext = path.extname(filepath).toLowerCase();
    if (!extensions.has(ext)) return false;
    const rel = path.relative(root, filepath).replace(/\\/g, '/');
    if (rel.startsWith('..')) return false;
    for (const seg of rel.split('/')) {
      if (excludeDirs.has(seg)) return false;
    }
    // Never instrument our own overlay source if imported inside workspace dev
    if (filepath.replace(/\\/g, '/').includes('/plugins/vite/overlay/')) return false;
    return true;
  };

  const handleRpcAction = async (action: string, payload: Record<string, unknown>): Promise<unknown> => {
    switch (action) {
      case 'inspect':
        return sync.inspect(String(payload.file ?? ''), Number(payload.line ?? 1), Number(payload.col ?? 1));
      case 'file':
        return sync.readFileTree(String(payload.file ?? ''));
      case 'palette':
        return sync.getPalette();
      case 'edit':
        return sync.applyEdit(payload as unknown as EditRequest);
      case 'undo':
        return sync.undo(payload as unknown as UndoRedoRequest);
      case 'redo':
        return sync.redo(payload as unknown as UndoRedoRequest);
      default:
        return { ok: false, error: `Unknown action: ${action}` };
    }
  };

  return {
    name: 'vae-visual-editor',
    apply: 'serve',
    enforce: 'pre',

    configResolved(cfg) {
      root = cfg.root;
      sync = new DiskSyncEngine({
        root,
        framework: options.framework,
        formatOnWrite: options.formatOnWrite,
      });
    },

    resolveId(id) {
      if (!enabled) return null;
      if (id === '/@vae-vite/entry.js' || id === 'virtual:vae-vite/client') return VIRTUAL_ENTRY_ID;
      if (id === '/@vae-vite/overlay.js') return VIRTUAL_OVERLAY_ID;
      return null;
    },

    load(id) {
      if (!enabled) return null;
      if (id === VIRTUAL_ENTRY_ID) {
        const clientConfig = {
          basePath,
          defaultOpen: options.defaultOpen ?? false,
          shortcut: options.shortcut ?? 'Alt+Shift+V',
          framework: sync.framework,
          usesTailwind: sync.usesTailwind,
          ideUrlTemplate: options.ideUrlTemplate ?? 'vscode://file/{file}:{line}:{col}',
          projectRoot: sync.root,
        };
        return `
import { mountVaeOverlay } from '/@vae-vite/overlay.js';
const __VAE_CFG__ = ${JSON.stringify(clientConfig)};
const __bootVaeOverlay = () => {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;
  if (window.__VAE_OVERLAY_MOUNTED__) return;
  window.__VAE_OVERLAY_MOUNTED__ = true;
  mountVaeOverlay({ ...__VAE_CFG__, hot: import.meta.hot });
};
if (typeof document !== 'undefined') {
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', __bootVaeOverlay, { once: true });
  } else {
    __bootVaeOverlay();
  }
}
`;
      }
      if (id === VIRTUAL_OVERLAY_ID) {
        return fs.readFileSync(resolveOverlayBundlePath(), 'utf8');
      }
      return null;
    },

    transform(code, id, transformOptions) {
      if (!enabled) return null;
      const cleanId = id.split('?')[0];

      // Zero-config injection into Solid Start / SSR client entry when no index.html is used
      if (
        !transformOptions?.ssr &&
        (cleanId.includes('virtual:solid-ssr-entry-client') ||
          cleanId.includes('virtual:solid-client-entry') ||
          cleanId.includes('solid-start/entry-client') ||
          /[\\/]entry-client\.[tj]sx?$/.test(cleanId)) &&
        !code.includes('/@vae-vite/entry.js')
      ) {
        return {
          code: `import '/@vae-vite/entry.js';\n${code}`,
          map: null,
        };
      }

      if (!isEligibleSource(id)) return null;
      const rel = path.relative(root, cleanId).replace(/\\/g, '/');
      const result = injectSourceLocations(code, { file: rel });
      if (result.taggedCount === 0) return null;
      return {
        code: result.code,
        map: result.map,
      };
    },

    transformIndexHtml() {
      if (!enabled) return;
      return [
        {
          tag: 'script',
          attrs: { type: 'module', src: '/@vae-vite/entry.js' },
          injectTo: 'body',
        },
      ];
    },

    configureServer(server: ViteDevServer) {
      if (!enabled) return;

      // Wire Vite HMR WebSocket channels
      for (const action of ['inspect', 'file', 'palette', 'edit', 'undo', 'redo'] as const) {
        server.ws.on(`vae:${action}`, async (data: { reqId?: string; payload?: Record<string, unknown> }, client) => {
          const reqId = data?.reqId;
          try {
            const result = await handleRpcAction(action, data?.payload ?? {});
            client.send('vae:response', { reqId, result });
          } catch (e) {
            client.send('vae:response', {
              reqId,
              result: { ok: false, error: (e as Error).message },
            });
          }
        });
      }

      // Broadcast external edits (IDE or AI coding agents) to connected overlays
      if (!watcherBound) {
        watcherBound = true;
        server.watcher.on('change', (changedPath: string) => {
          if (!isEligibleSource(changedPath)) return;
          const status = sync.consumeSelfWrite(changedPath);
          if (!status || !status.isExternal) return;
          try {
            const source = fs.readFileSync(changedPath, 'utf8');
            const pages = pagesOf(status.rel, source);
            server.ws.send('vae:external-change', {
              file: status.rel,
              hash: status.hash,
              mtimeMs: status.mtimeMs,
              pages,
              source: 'external',
            });
          } catch {
            /* ignore transient read errors */
          }
        });
      }

      // HTTP API middleware (fallback transport + automation + WebMCP diagnostics)
      server.middlewares.use(async (req, res, next) => {
        const urlStr = req.url ?? '';
        if (!urlStr.startsWith(`${basePath}/api/`)) {
          next();
          return;
        }
        const parsedUrl = new URL(urlStr, 'http://localhost');
        const endpoint = parsedUrl.pathname.slice(`${basePath}/api/`.length);

        try {
          if (req.method === 'GET' && endpoint === 'health') {
            sendJson(res, 200, {
              ok: true,
              framework: sync.framework,
              usesTailwind: sync.usesTailwind,
              root: sync.root,
            });
            return;
          }

          if (req.method === 'GET' && endpoint === 'inspect') {
            const file = parsedUrl.searchParams.get('file') ?? '';
            const line = Number(parsedUrl.searchParams.get('line') ?? '1');
            const col = Number(parsedUrl.searchParams.get('col') ?? '1');
            sendJson(res, 200, sync.inspect(file, line, col));
            return;
          }

          if (req.method === 'GET' && endpoint === 'file') {
            const file = parsedUrl.searchParams.get('file') ?? '';
            sendJson(res, 200, sync.readFileTree(file));
            return;
          }

          if (req.method === 'GET' && endpoint === 'palette') {
            sendJson(res, 200, sync.getPalette());
            return;
          }

          if (req.method === 'POST') {
            if (!isSameOriginMutation(req)) {
              sendJson(res, 403, { ok: false, error: 'Cross-origin mutation rejected' });
              return;
            }
            const body = await readJsonBody(req);
            if (endpoint === 'edit' || endpoint === 'undo' || endpoint === 'redo') {
              const result = await handleRpcAction(endpoint, body);
              sendJson(res, 200, result);
              return;
            }
            if (endpoint === 'open-in-editor') {
              const file = String(body.file ?? '');
              const line = Number(body.line ?? 1);
              const col = Number(body.col ?? 1);
              const resolved = sync.resolveSafePath(file);
              const template = options.ideUrlTemplate ?? 'vscode://file/{file}:{line}:{col}';
              const uri = template
                .replace('{file}', encodeURI(resolved.abs.replace(/\\/g, '/')))
                .replace('{line}', String(line))
                .replace('{col}', String(col));
              sendJson(res, 200, { ok: true, uri, absFile: resolved.abs, line, col });
              return;
            }
          }

          sendJson(res, 404, { ok: false, error: `Unknown endpoint: ${endpoint}` });
        } catch (e) {
          sendJson(res, 400, { ok: false, error: (e as Error).message });
        }
      });
    },
  };
}

export default vaeVisualEditor;
