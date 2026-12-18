import type {
  EditRequest,
  EditResponse,
  ExternalChangeEvent,
  FileTreeResult,
  InspectResult,
  PaletteResult,
  UndoRedoRequest,
} from '../src/types.js';

export interface ViteHotLike {
  send(event: string, data?: unknown): void;
  on(event: string, cb: (data: unknown) => void): void;
}

export interface OverlayConfig {
  basePath: string;
  defaultOpen: boolean;
  shortcut: string;
  framework: 'solid' | 'react' | 'unknown';
  usesTailwind: boolean;
  ideUrlTemplate: string;
  projectRoot: string;
  hot?: ViteHotLike;
}

interface PendingRpc {
  resolve: (value: unknown) => void;
  reject: (err: Error) => void;
  timer: ReturnType<typeof setTimeout>;
}

export class VaeTransportClient {
  private readonly pending = new Map<string, PendingRpc>();
  private readonly externalListeners = new Set<(evt: ExternalChangeEvent) => void>();
  private seq = 0;

  constructor(private readonly cfg: OverlayConfig) {
    if (cfg.hot) {
      cfg.hot.on('vae:response', (raw) => {
        const msg = raw as { reqId?: string; result?: unknown } | undefined;
        if (!msg?.reqId) return;
        const p = this.pending.get(msg.reqId);
        if (!p) return;
        this.pending.delete(msg.reqId);
        clearTimeout(p.timer);
        p.resolve(msg.result);
      });
      cfg.hot.on('vae:external-change', (raw) => {
        const evt = raw as ExternalChangeEvent;
        for (const fn of this.externalListeners) fn(evt);
      });
    }
  }

  onExternalChange(fn: (evt: ExternalChangeEvent) => void): () => void {
    this.externalListeners.add(fn);
    return () => this.externalListeners.delete(fn);
  }

  private wsCall<T>(action: string, payload: unknown): Promise<T> {
    if (!this.cfg.hot) {
      return Promise.reject(new Error('Vite HMR socket unavailable'));
    }
    const reqId = `vae-${++this.seq}-${Date.now()}`;
    return new Promise<T>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(reqId);
        reject(new Error(`Timed out waiting for vae:${action}`));
      }, 6000);
      this.pending.set(reqId, {
        resolve: resolve as (v: unknown) => void,
        reject,
        timer,
      });
      this.cfg.hot!.send(`vae:${action}`, { reqId, payload });
    });
  }

  private async httpGet<T>(path: string): Promise<T> {
    const res = await fetch(`${this.cfg.basePath}/api/${path}`, {
      headers: { Accept: 'application/json' },
    });
    return (await res.json()) as T;
  }

  private async httpPost<T>(path: string, body: unknown): Promise<T> {
    const res = await fetch(`${this.cfg.basePath}/api/${path}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify(body),
    });
    return (await res.json()) as T;
  }

  async inspect(file: string, line: number, col: number): Promise<InspectResult> {
    if (this.cfg.hot) {
      try {
        const r = await this.wsCall<InspectResult>('inspect', { file, line, col });
        if (r && (r as { ok?: boolean }).ok) return r;
      } catch {
        /* fallback to HTTP */
      }
    }
    const qs = new URLSearchParams({ file, line: String(line), col: String(col) });
    return this.httpGet<InspectResult>(`inspect?${qs.toString()}`);
  }

  async fileTree(file: string): Promise<FileTreeResult> {
    if (this.cfg.hot) {
      try {
        const r = await this.wsCall<FileTreeResult>('file', { file });
        if (r && (r as { ok?: boolean }).ok) return r;
      } catch {
        /* fallback */
      }
    }
    const qs = new URLSearchParams({ file });
    return this.httpGet<FileTreeResult>(`file?${qs.toString()}`);
  }

  async palette(): Promise<PaletteResult> {
    if (this.cfg.hot) {
      try {
        const r = await this.wsCall<PaletteResult>('palette', {});
        if (r && (r as { ok?: boolean }).ok) return r;
      } catch {
        /* fallback */
      }
    }
    return this.httpGet<PaletteResult>('palette');
  }

  async edit(req: EditRequest): Promise<EditResponse> {
    if (this.cfg.hot) {
      try {
        return await this.wsCall<EditResponse>('edit', req);
      } catch {
        /* fallback */
      }
    }
    return this.httpPost<EditResponse>('edit', req);
  }

  async undo(req: UndoRedoRequest): Promise<EditResponse> {
    if (this.cfg.hot) {
      try {
        return await this.wsCall<EditResponse>('undo', req);
      } catch {
        /* fallback */
      }
    }
    return this.httpPost<EditResponse>('undo', req);
  }

  async redo(req: UndoRedoRequest): Promise<EditResponse> {
    if (this.cfg.hot) {
      try {
        return await this.wsCall<EditResponse>('redo', req);
      } catch {
        /* fallback */
      }
    }
    return this.httpPost<EditResponse>('redo', req);
  }

  async openInEditor(file: string, line: number, col: number): Promise<{ ok: boolean; uri?: string }> {
    return this.httpPost('open-in-editor', { file, line, col });
  }
}
