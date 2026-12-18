import { execFile } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { promisify } from 'node:util';
import {
  applyEdit,
  applyEditAtLocation,
  computeDiffSummary,
  inspectAtLocation,
  loadToolkit,
  pagesOf,
  scanProjectComponents,
  SourceEditError,
  type EditOp,
  type WidgetSpec,
} from '@devcentr/vae-solid-adapter';
import type {
  EditRequest,
  EditResponse,
  FileTreeResult,
  FrameworkKind,
  InspectResult,
  PaletteResult,
  UndoRedoRequest,
} from './types.js';

const execFileAsync = promisify(execFile);

interface HistoryStack {
  undo: { before: string; after: string }[];
  redo: { before: string; after: string }[];
}

export interface DiskSyncOptions {
  root: string;
  framework?: 'solid' | 'react';
  formatOnWrite?: boolean;
  maxHistory?: number;
}

export function sha256(content: string): string {
  return crypto.createHash('sha256').update(content, 'utf8').digest('hex');
}

export class DiskSyncEngine {
  readonly root: string;
  readonly framework: FrameworkKind;
  readonly usesTailwind: boolean;
  private readonly formatOnWrite: boolean;
  private readonly maxHistory: number;
  private readonly locks = new Map<string, Promise<unknown>>();
  private readonly history = new Map<string, HistoryStack>();
  private readonly selfWrittenHashes = new Map<string, string>();

  constructor(options: DiskSyncOptions) {
    this.root = path.resolve(options.root);
    this.formatOnWrite = options.formatOnWrite ?? false;
    this.maxHistory = options.maxHistory ?? 50;
    const detected = this.detectProjectMeta();
    this.framework = options.framework ?? detected.framework;
    this.usesTailwind = detected.usesTailwind;
  }

  private detectProjectMeta(): { framework: FrameworkKind; usesTailwind: boolean } {
    let framework: FrameworkKind = 'unknown';
    let usesTailwind = false;

    const pkgPath = path.join(this.root, 'package.json');
    if (fs.existsSync(pkgPath)) {
      try {
        const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8')) as {
          dependencies?: Record<string, string>;
          devDependencies?: Record<string, string>;
        };
        const deps = { ...pkg.dependencies, ...pkg.devDependencies };
        if (deps['solid-js'] || deps['@solidjs/web'] || deps['@solidjs/start'] || deps['@solidjs/vite-plugin']) {
          framework = 'solid';
        } else if (deps['react'] || deps['react-dom']) {
          framework = 'react';
        }
        if (deps['tailwindcss'] || deps['@tailwindcss/vite'] || deps['unocss']) {
          usesTailwind = true;
        }
      } catch {
        /* ignore malformed package.json */
      }
    }

    if (!usesTailwind) {
      for (const rel of ['tailwind.config.js', 'tailwind.config.ts', 'tailwind.config.mjs', 'uno.config.ts']) {
        if (fs.existsSync(path.join(this.root, rel))) {
          usesTailwind = true;
          break;
        }
      }
    }
    if (!usesTailwind) {
      for (const rel of ['src/index.css', 'src/styles.css', 'src/app.css']) {
        const p = path.join(this.root, rel);
        if (fs.existsSync(p)) {
          const css = fs.readFileSync(p, 'utf8');
          if (/@import\s+["']tailwindcss["']|@tailwind\s+utilities/.test(css)) {
            usesTailwind = true;
            break;
          }
        }
      }
    }

    return { framework, usesTailwind };
  }

  /** Resolves a project-relative path and rejects traversal or node_modules writes. */
  resolveSafePath(relOrAbs: string): { rel: string; abs: string } {
    const cleaned = relOrAbs.replace(/\\/g, '/').replace(/^\/+/, '');
    const candidate = path.isAbsolute(relOrAbs) ? path.resolve(relOrAbs) : path.resolve(this.root, cleaned);
    const relFromRoot = path.relative(this.root, candidate);
    if (!relFromRoot || relFromRoot.startsWith('..') || path.isAbsolute(relFromRoot)) {
      throw new SourceEditError(`Refused path outside project root: ${relOrAbs}`);
    }
    const normRel = relFromRoot.replace(/\\/g, '/');
    if (normRel.split('/').includes('node_modules') || normRel.split('/').includes('.git')) {
      throw new SourceEditError(`Refused protected path: ${normRel}`);
    }
    return { rel: normRel, abs: candidate };
  }

  private withFileLock<T>(absPath: string, fn: () => Promise<T>): Promise<T> {
    const prev = this.locks.get(absPath) ?? Promise.resolve();
    const next = prev.then(fn, fn);
    const tail = next.then(
      () => undefined,
      () => undefined,
    );
    this.locks.set(absPath, tail);
    return next.finally(() => {
      if (this.locks.get(absPath) === tail) {
        this.locks.delete(absPath);
      }
    });
  }

  private readSnapshot(absPath: string): { source: string; hash: string; mtimeMs: number } {
    if (!fs.existsSync(absPath)) {
      throw new SourceEditError(`File not found: ${path.relative(this.root, absPath)}`);
    }
    const stat = fs.statSync(absPath);
    const source = fs.readFileSync(absPath, 'utf8');
    return { source, hash: sha256(source), mtimeMs: stat.mtimeMs };
  }

  private async maybeFormat(absPath: string, content: string): Promise<string> {
    if (!this.formatOnWrite) return content;
    try {
      const { stdout } = await execFileAsync('dprint', ['fmt', '--stdin', absPath], {
        cwd: this.root,
        timeout: 3000,
        windowsHide: true,
        maxBuffer: 4 * 1024 * 1024,
        // eslint-disable-next-line @typescript-eslint/no-explicit-any
        input: content as any,
      } as Parameters<typeof execFileAsync>[2]);
      if (typeof stdout === 'string' && stdout.trim().length > 0) return stdout;
    } catch {
      /* formatter not installed; keep AST-preserved output */
    }
    return content;
  }

  private getHistory(rel: string): HistoryStack {
    let h = this.history.get(rel);
    if (!h) {
      h = { undo: [], redo: [] };
      this.history.set(rel, h);
    }
    return h;
  }

  canUndo(rel: string): boolean {
    return (this.history.get(rel)?.undo.length ?? 0) > 0;
  }

  canRedo(rel: string): boolean {
    return (this.history.get(rel)?.redo.length ?? 0) > 0;
  }

  /** Returns true if a file watcher event matches our own most recent write hash. */
  consumeSelfWrite(absPath: string): { isExternal: boolean; hash: string; mtimeMs: number; rel: string } | null {
    let resolved: { rel: string; abs: string };
    try {
      resolved = this.resolveSafePath(absPath);
    } catch {
      return null;
    }
    if (!fs.existsSync(resolved.abs)) return null;
    const snap = this.readSnapshot(resolved.abs);
    const expected = this.selfWrittenHashes.get(resolved.abs);
    if (expected && expected === snap.hash) {
      this.selfWrittenHashes.delete(resolved.abs);
      return { isExternal: false, hash: snap.hash, mtimeMs: snap.mtimeMs, rel: resolved.rel };
    }
    return { isExternal: true, hash: snap.hash, mtimeMs: snap.mtimeMs, rel: resolved.rel };
  }

  inspect(file: string, line: number, col: number): InspectResult {
    const { rel, abs } = this.resolveSafePath(file);
    const snap = this.readSnapshot(abs);
    const pages = pagesOf(rel, snap.source);
    const info = inspectAtLocation(rel, snap.source, line, col);
    if (!info) {
      throw new SourceEditError(`No JSX element found at ${rel}:${line}:${col}`);
    }
    return {
      ok: true,
      file: rel,
      line: info.node.line ?? line,
      col: info.node.col ?? col,
      hash: snap.hash,
      mtimeMs: snap.mtimeMs,
      framework: this.framework,
      usesTailwind: this.usesTailwind,
      pages,
      info,
    };
  }

  readFileTree(file: string): FileTreeResult {
    const { rel, abs } = this.resolveSafePath(file);
    const snap = this.readSnapshot(abs);
    const pages = pagesOf(rel, snap.source);
    return {
      ok: true,
      file: rel,
      hash: snap.hash,
      mtimeMs: snap.mtimeMs,
      pages,
      source: snap.source,
    };
  }

  getPalette(): PaletteResult {
    const items: WidgetSpec[] = [];
    const dom = loadToolkit(
      { id: 'solid-dom', name: 'HTML', package: 'solid-dom', import: 'solid-js', adapter: 'solid' },
      this.root,
    );
    items.push(...dom.widgets);

    if (this.framework !== 'react') {
      const flow = loadToolkit(
        { id: 'solid-flow', name: 'Solid Control Flow', package: 'solid-js', import: 'solid-js', adapter: 'solid' },
        this.root,
      );
      items.push(...flow.widgets);
    }

    const projectComps = scanProjectComponents(this.root);
    items.push(...projectComps);

    // Inspect well-known UI libraries if present in node_modules
    for (const pkgName of ['@kobalte/core', '@ark-ui/solid', '@corvu/accordion', 'lucide-solid']) {
      if (fs.existsSync(path.join(this.root, 'node_modules', pkgName))) {
        const res = loadToolkit(
          { id: pkgName, name: pkgName, package: pkgName, import: pkgName, adapter: 'solid' },
          this.root,
        );
        items.push(...res.widgets);
      }
    }

    return {
      ok: true,
      framework: this.framework,
      usesTailwind: this.usesTailwind,
      items,
    };
  }

  async applyEdit(req: EditRequest): Promise<EditResponse> {
    const provenance = req.provenance ?? 'human';
    let resolved: { rel: string; abs: string };
    try {
      resolved = this.resolveSafePath(req.file);
    } catch (e) {
      return { ok: false, error: (e as Error).message };
    }

    return this.withFileLock(resolved.abs, async () => {
      let snap: { source: string; hash: string; mtimeMs: number };
      try {
        snap = this.readSnapshot(resolved.abs);
      } catch (e) {
        return { ok: false, error: (e as Error).message };
      }

      if (req.baseHash && req.baseHash !== snap.hash) {
        const pages = pagesOf(resolved.rel, snap.source);
        const info =
          req.line != null && req.col != null
            ? inspectAtLocation(resolved.rel, snap.source, req.line, req.col)
            : undefined;
        return {
          ok: false,
          conflict: true,
          error: `File ${resolved.rel} was modified externally (IDE or AI agent) before this edit could be applied.`,
          file: resolved.rel,
          currentHash: snap.hash,
          currentMtimeMs: snap.mtimeMs,
          pages,
          info,
        };
      }

      let op: EditOp = req.op;
      if (op.op === 'updateClassTokens' && !op.attrName) {
        op = { ...op, attrName: this.framework === 'react' ? 'className' : 'class' };
      }

      let nextSource: string;
      try {
        if (req.line != null && req.col != null) {
          nextSource = applyEditAtLocation(resolved.rel, snap.source, { line: req.line, col: req.col }, op);
        } else if (req.page) {
          nextSource = applyEdit(resolved.rel, snap.source, req.page, op);
        } else {
          return { ok: false, error: 'Either (line, col) or page is required for edit' };
        }
      } catch (e) {
        return { ok: false, error: (e as Error).message };
      }

      nextSource = await this.maybeFormat(resolved.abs, nextSource);
      const nextHash = sha256(nextSource);

      this.selfWrittenHashes.set(resolved.abs, nextHash);
      fs.writeFileSync(resolved.abs, nextSource, 'utf8');
      const stat = fs.statSync(resolved.abs);

      const stack = this.getHistory(resolved.rel);
      stack.undo.push({ before: snap.source, after: nextSource });
      if (stack.undo.length > this.maxHistory) stack.undo.shift();
      stack.redo = [];

      const pages = pagesOf(resolved.rel, nextSource);
      const info =
        req.line != null && req.col != null
          ? inspectAtLocation(resolved.rel, nextSource, req.line, req.col)
          : undefined;

      return {
        ok: true,
        file: resolved.rel,
        hash: nextHash,
        mtimeMs: stat.mtimeMs,
        diff: computeDiffSummary(snap.source, nextSource),
        pages,
        info,
        canUndo: stack.undo.length > 0,
        canRedo: stack.redo.length > 0,
        provenance,
      };
    });
  }

  async undo(req: UndoRedoRequest): Promise<EditResponse> {
    return this.applyHistoryStep(req, 'undo');
  }

  async redo(req: UndoRedoRequest): Promise<EditResponse> {
    return this.applyHistoryStep(req, 'redo');
  }

  private async applyHistoryStep(req: UndoRedoRequest, dir: 'undo' | 'redo'): Promise<EditResponse> {
    let resolved: { rel: string; abs: string };
    try {
      resolved = this.resolveSafePath(req.file);
    } catch (e) {
      return { ok: false, error: (e as Error).message };
    }

    return this.withFileLock(resolved.abs, async () => {
      const snap = this.readSnapshot(resolved.abs);
      if (req.baseHash && req.baseHash !== snap.hash) {
        return {
          ok: false,
          conflict: true,
          error: `Cannot ${dir} ${resolved.rel}: file changed externally since last visual edit.`,
          file: resolved.rel,
          currentHash: snap.hash,
          currentMtimeMs: snap.mtimeMs,
          pages: pagesOf(resolved.rel, snap.source),
          info:
            req.line != null && req.col != null
              ? inspectAtLocation(resolved.rel, snap.source, req.line, req.col)
              : undefined,
        };
      }

      const stack = this.getHistory(resolved.rel);
      const list = dir === 'undo' ? stack.undo : stack.redo;
      const entry = list.pop();
      if (!entry) {
        return { ok: false, error: `Nothing to ${dir} for ${resolved.rel}` };
      }

      const targetText = dir === 'undo' ? entry.before : entry.after;
      const oppositeList = dir === 'undo' ? stack.redo : stack.undo;
      oppositeList.push(entry);

      const nextHash = sha256(targetText);
      this.selfWrittenHashes.set(resolved.abs, nextHash);
      fs.writeFileSync(resolved.abs, targetText, 'utf8');
      const stat = fs.statSync(resolved.abs);

      return {
        ok: true,
        file: resolved.rel,
        hash: nextHash,
        mtimeMs: stat.mtimeMs,
        diff: computeDiffSummary(snap.source, targetText),
        pages: pagesOf(resolved.rel, targetText),
        info:
          req.line != null && req.col != null
            ? inspectAtLocation(resolved.rel, targetText, req.line, req.col)
            : undefined,
        canUndo: stack.undo.length > 0,
        canRedo: stack.redo.length > 0,
        provenance: 'human',
      };
    });
  }
}
