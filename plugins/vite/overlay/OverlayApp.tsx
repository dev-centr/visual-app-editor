import { createEffect, createMemo, createSignal, onSettled, Show } from 'solid-js';
import type {
  EditOp,
  LocatedNodeInfo,
  PageInfo,
  PatchDiff,
  WidgetSpec,
} from '@devcentr/vae-solid-adapter';
import { CanvasHighlight, type BoxRect } from './CanvasHighlight.js';
import type { OverlayConfig, VaeTransportClient } from './client.js';
import { CommandDock } from './CommandDock.js';
import { InspectorPanel } from './InspectorPanel.js';
import { PalettePanel } from './PalettePanel.js';
import { TreePanel } from './TreePanel.js';
import { registerVaeWebMcpTools } from './webmcp.js';
import type { DeviceViewportPreset } from '../src/types.js';

export interface OverlayAppProps {
  config: OverlayConfig;
  client: VaeTransportClient;
  hostElement: HTMLElement;
}

function parseSourceCoord(raw: string): { file: string; line: number; col: number } | null {
  const m = /^(.*):(\d+):(\d+)$/.exec(raw);
  if (!m) return null;
  return { file: m[1], line: Number(m[2]), col: Number(m[3]) };
}

function findTaggedElementFromEvent(e: Event, hostElement: HTMLElement): HTMLElement | null {
  const path = e.composedPath();
  if (path.includes(hostElement)) return null;
  for (const node of path) {
    if (node instanceof HTMLElement && node.dataset.vaeSource) {
      return node;
    }
    if (node instanceof Element) {
      const attr = node.getAttribute('data-vae-source');
      if (attr) return node as HTMLElement;
    }
  }
  return null;
}

function measureElement(el: Element): BoxRect | null {
  const source = el.getAttribute('data-vae-source');
  if (!source) return null;
  const r = el.getBoundingClientRect();
  return {
    top: r.top,
    left: r.left,
    width: r.width,
    height: r.height,
    tag: el.tagName.toLowerCase(),
    source,
  };
}

export function OverlayApp(props: OverlayAppProps) {
  const [editMode, setEditMode] = createSignal(props.config.defaultOpen);
  const [leftOpen, setLeftOpen] = createSignal(false);
  const [rightOpen, setRightOpen] = createSignal(props.config.defaultOpen);
  const [leftTab, setLeftTab] = createSignal<'tree' | 'palette'>('tree');

  const [selectedSource, setSelectedSource] = createSignal<string | null>(null);
  const [selectedFile, setSelectedFile] = createSignal<string | null>(null);
  const [selectedLine, setSelectedLine] = createSignal<number | null>(null);
  const [selectedCol, setSelectedCol] = createSignal<number | null>(null);
  const [currentHash, setCurrentHash] = createSignal<string>('');
  const [pages, setPages] = createSignal<PageInfo[]>([]);
  const [inspectedInfo, setInspectedInfo] = createSignal<LocatedNodeInfo | null>(null);
  const [paletteItems, setPaletteItems] = createSignal<WidgetSpec[]>([]);
  const [lastDiff, setLastDiff] = createSignal<PatchDiff | null>(null);
  const [canUndo, setCanUndo] = createSignal(false);
  const [canRedo, setCanRedo] = createSignal(false);
  const [syncStatus, setSyncStatus] = createSignal('Ready');
  const [conflictMsg, setConflictMsg] = createSignal<string | null>(null);
  const [errorMsg, setErrorMsg] = createSignal<string | null>(null);
  const [viewportId, setViewportId] = createSignal('full');

  const [hoverRect, setHoverRect] = createSignal<BoxRect | null>(null);
  const [selectedRect, setSelectedRect] = createSignal<BoxRect | null>(null);

  // Inline double-click canvas text editor state
  const [inlineEdit, setInlineEdit] = createSignal<{
    top: number;
    left: number;
    width: number;
    value: string;
  } | null>(null);

  // Human confirmation modal for destructive WebMCP agent edits
  const [confirmState, setConfirmState] = createSignal<{
    message: string;
    resolve: (ok: boolean) => void;
  } | null>(null);

  const refreshSelectedRect = () => {
    const src = selectedSource();
    if (!src) {
      setSelectedRect(null);
      return;
    }
    const el = document.querySelector(`[data-vae-source="${CSS.escape(src)}"]`);
    setSelectedRect(el ? measureElement(el) : null);
  };

  createEffect(
    () => selectedSource(),
    () => refreshSelectedRect(),
  );

  const loadPaletteIfNeeded = async () => {
    if (paletteItems().length > 0) return;
    try {
      const res = await props.client.palette();
      if (res.ok) setPaletteItems(res.items);
    } catch {
      /* ignore */
    }
  };

  const selectAtCoord = async (file: string, line: number, col: number) => {
    setErrorMsg(null);
    setConflictMsg(null);
    try {
      const res = await props.client.inspect(file, line, col);
      if (!res.ok) return;
      const coord = `${res.file}:${res.line}:${res.col}`;
      setSelectedSource(coord);
      setSelectedFile(res.file);
      setSelectedLine(res.line);
      setSelectedCol(res.col);
      setCurrentHash(res.hash);
      setPages(res.pages);
      setInspectedInfo(res.info);
      setRightOpen(true);
      setSyncStatus('Synced');
      refreshSelectedRect();
      void loadPaletteIfNeeded();
      return res;
    } catch (e) {
      setErrorMsg((e as Error).message);
      return null;
    }
  };

  const selectBySourceString = async (sourceStr: string) => {
    const parsed = parseSourceCoord(sourceStr);
    if (!parsed) return { ok: false, error: `Invalid source coordinate: ${sourceStr}` };
    return selectAtCoord(parsed.file, parsed.line, parsed.col);
  };

  const applyOp = async (op: EditOp, provenance: 'human' | 'agent' = 'human', overrideCoord?: string) => {
    const coordStr = overrideCoord ?? selectedSource();
    const coord = coordStr ? parseSourceCoord(coordStr) : null;
    if (!coord) return { ok: false, error: 'No element selected' };

    setErrorMsg(null);
    setConflictMsg(null);
    setSyncStatus('Writing...');

    let baseHash = currentHash();
    if (overrideCoord && overrideCoord !== selectedSource()) {
      const fresh = await props.client.inspect(coord.file, coord.line, coord.col);
      baseHash = fresh.hash;
    }

    const res = await props.client.edit({
      file: coord.file,
      line: coord.line,
      col: coord.col,
      baseHash,
      op,
      provenance,
    });

    if (!res.ok) {
      if (res.conflict) {
        setConflictMsg(res.error);
        setSyncStatus('Conflict');
      } else {
        setErrorMsg(res.error);
        setSyncStatus('Rejected');
      }
      return res;
    }

    setCurrentHash(res.hash);
    setPages(res.pages);
    if (res.info) {
      setInspectedInfo(res.info);
      const nextCoord = `${res.file}:${res.info.node.line ?? coord.line}:${res.info.node.col ?? coord.col}`;
      setSelectedSource(nextCoord);
      setSelectedLine(res.info.node.line ?? coord.line);
      setSelectedCol(res.info.node.col ?? coord.col);
    }
    setLastDiff(res.diff);
    setCanUndo(res.canUndo);
    setCanRedo(res.canRedo);
    setSyncStatus(provenance === 'agent' ? 'Agent Synced' : 'Disk Saved');
    setTimeout(refreshSelectedRect, 60);
    return res;
  };

  const handleUndo = async () => {
    const file = selectedFile();
    if (!file) return;
    const res = await props.client.undo({
      file,
      baseHash: currentHash(),
      line: selectedLine() ?? undefined,
      col: selectedCol() ?? undefined,
    });
    if (!res.ok) {
      if (res.conflict) setConflictMsg(res.error);
      else setErrorMsg(res.error);
      return;
    }
    setCurrentHash(res.hash);
    setPages(res.pages);
    if (res.info) setInspectedInfo(res.info);
    setLastDiff(res.diff);
    setCanUndo(res.canUndo);
    setCanRedo(res.canRedo);
    setSyncStatus('Undone');
    setTimeout(refreshSelectedRect, 60);
  };

  const handleRedo = async () => {
    const file = selectedFile();
    if (!file) return;
    const res = await props.client.redo({
      file,
      baseHash: currentHash(),
      line: selectedLine() ?? undefined,
      col: selectedCol() ?? undefined,
    });
    if (!res.ok) {
      if (res.conflict) setConflictMsg(res.error);
      else setErrorMsg(res.error);
      return;
    }
    setCurrentHash(res.hash);
    setPages(res.pages);
    if (res.info) setInspectedInfo(res.info);
    setLastDiff(res.diff);
    setCanUndo(res.canUndo);
    setCanRedo(res.canRedo);
    setSyncStatus('Redone');
    setTimeout(refreshSelectedRect, 60);
  };

  const applyViewport = (preset: DeviceViewportPreset) => {
    setViewportId(preset.id);
    if (preset.width == null) {
      document.body.style.maxWidth = '';
      document.body.style.margin = '';
      document.body.style.outline = '';
    } else {
      document.body.style.maxWidth = `${preset.width}px`;
      document.body.style.margin = '0 auto';
      document.body.style.outline = '1px solid #2e373d';
    }
    setTimeout(refreshSelectedRect, 40);
  };

  const confirmDestructive = (message: string): Promise<boolean> => {
    return new Promise((resolve) => {
      setConfirmState({ message, resolve });
    });
  };

  onSettled(() => {
    void loadPaletteIfNeeded();

    const onMouseMove = (e: MouseEvent) => {
      if (!editMode()) {
        setHoverRect(null);
        return;
      }
      const el = findTaggedElementFromEvent(e, props.hostElement);
      setHoverRect(el ? measureElement(el) : null);
    };

    const onClick = (e: MouseEvent) => {
      if (!editMode()) return;
      if (e.composedPath().includes(props.hostElement)) return;
      const el = findTaggedElementFromEvent(e, props.hostElement);
      if (!el) return;
      e.preventDefault();
      e.stopPropagation();
      const src = el.getAttribute('data-vae-source');
      if (src) void selectBySourceString(src);
    };

    const onDblClick = (e: MouseEvent) => {
      if (!editMode()) return;
      if (e.composedPath().includes(props.hostElement)) return;
      const el = findTaggedElementFromEvent(e, props.hostElement);
      if (!el) return;
      e.preventDefault();
      e.stopPropagation();
      const src = el.getAttribute('data-vae-source');
      if (!src) return;
      void selectBySourceString(src).then(() => {
        const rect = el.getBoundingClientRect();
        const currentText = inspectedInfo()?.node.text ?? el.textContent?.trim() ?? '';
        setInlineEdit({
          top: Math.max(8, rect.top),
          left: Math.max(8, rect.left),
          width: Math.max(220, rect.width),
          value: currentText,
        });
      });
    };

    const onKeyDown = (e: KeyboardEvent) => {
      if (e.altKey && e.shiftKey && e.key.toLowerCase() === 'v') {
        e.preventDefault();
        setEditMode((v) => !v);
        return;
      }
      if (!editMode()) return;
      if (e.key === 'Escape') {
        if (inlineEdit()) setInlineEdit(null);
        else setEditMode(false);
      }
    };

    const onScrollOrResize = () => {
      refreshSelectedRect();
    };

    window.addEventListener('mousemove', onMouseMove, true);
    window.addEventListener('click', onClick, true);
    window.addEventListener('dblclick', onDblClick, true);
    window.addEventListener('keydown', onKeyDown, true);
    window.addEventListener('scroll', onScrollOrResize, true);
    window.addEventListener('resize', onScrollOrResize, true);

    const observer = new MutationObserver(() => {
      refreshSelectedRect();
    });
    if (document.body) {
      observer.observe(document.body, { childList: true, subtree: true, attributes: true });
    }

    const unsubExternal = props.client.onExternalChange((evt) => {
      if (evt.file === selectedFile()) {
        setSyncStatus('External Edit');
        setPages(evt.pages);
        const ln = selectedLine();
        const cl = selectedCol();
        if (ln && cl) {
          void selectAtCoord(evt.file, ln, cl);
        } else {
          setCurrentHash(evt.hash);
        }
      }
    });

    const unsubMcp = registerVaeWebMcpTools({
      getState: () => ({
        editMode: editMode(),
        open: rightOpen() || leftOpen(),
        selectedSource: selectedSource(),
        framework: props.config.framework,
        usesTailwind: props.config.usesTailwind,
      }),
      listElements: (limit = 50) => {
        const els = Array.from(document.querySelectorAll('[data-vae-source]')).filter(
          (el) => !props.hostElement.contains(el),
        );
        return els.slice(0, limit).map((el) => ({
          source: el.getAttribute('data-vae-source') ?? '',
          tag: el.tagName.toLowerCase(),
          text: (el.textContent ?? '').replace(/\s+/g, ' ').trim().slice(0, 80),
        }));
      },
      selectBySource: (source) => selectBySourceString(source),
      applyEdit: (source, op, provenance) => applyOp(op, provenance, source),
      confirmDestructive,
    });

    // Expose programmatic test/dev helper on window
    (window as unknown as Record<string, unknown>).__VAE_DEVTOOLS__ = {
      setEditMode: (v: boolean) => setEditMode(v),
      selectBySource: selectBySourceString,
      applyEdit: (source: string, op: EditOp) => applyOp(op, 'human', source),
      getState: () => ({
        editMode: editMode(),
        selectedSource: selectedSource(),
        hash: currentHash(),
        syncStatus: syncStatus(),
      }),
    };

    return () => {
      window.removeEventListener('mousemove', onMouseMove, true);
      window.removeEventListener('click', onClick, true);
      window.removeEventListener('dblclick', onDblClick, true);
      window.removeEventListener('keydown', onKeyDown, true);
      window.removeEventListener('scroll', onScrollOrResize, true);
      window.removeEventListener('resize', onScrollOrResize, true);
      observer.disconnect();
      unsubExternal();
      unsubMcp();
      document.body.style.maxWidth = '';
      document.body.style.margin = '';
      document.body.style.outline = '';
    };
  });

  const parentNodeLoc = createMemo(() => {
    const anc = inspectedInfo()?.ancestors;
    if (!anc || anc.length === 0 || !selectedFile()) return null;
    return { file: selectedFile()!, line: anc[0].line, col: anc[0].col };
  });

  const siblingNav = createMemo(() => {
    const info = inspectedInfo();
    if (!info?.path || info.path.length === 0) return { up: false, down: false };
    const idx = info.path[info.path.length - 1];
    const parentPath = info.path.slice(0, -1);
    const page = pages().find((p) => p.name === info.page);
    let cur = page?.root;
    for (const seg of parentPath) {
      cur = cur?.children[seg];
    }
    const len = cur?.children.length ?? 0;
    return { up: idx > 0, down: idx >= 0 && idx < len - 1 };
  });

  const openIde = async () => {
    const file = selectedFile();
    const ln = selectedLine();
    const cl = selectedCol();
    if (!file || !ln || !cl) return;
    const res = await props.client.openInEditor(file, ln, cl);
    if (res.ok && res.uri) {
      window.open(res.uri, '_blank', 'noopener');
    }
  };

  return (
    <div class="vae-root" data-vae-ui="root">
      <Show when={editMode()}>
        <CanvasHighlight
          hover={hoverRect()}
          selected={selectedRect()}
          hasParent={Boolean(parentNodeLoc())}
          canMoveUp={siblingNav().up}
          canMoveDown={siblingNav().down}
          onSelectParent={() => {
            const p = parentNodeLoc();
            if (p) void selectAtCoord(p.file, p.line, p.col);
          }}
          onMoveUp={() => {
            const info = inspectedInfo();
            if (info) void applyOp({ op: 'moveInList', path: info.node.path, delta: -1 });
          }}
          onMoveDown={() => {
            const info = inspectedInfo();
            if (info) void applyOp({ op: 'moveInList', path: info.node.path, delta: 1 });
          }}
          onDuplicate={() => {
            const info = inspectedInfo();
            if (info) void applyOp({ op: 'duplicateNode', path: info.node.path });
          }}
          onWrap={() => {
            const info = inspectedInfo();
            if (info) void applyOp({ op: 'wrapNode', path: info.node.path, wrapper: 'div' });
          }}
          onDelete={() => {
            const info = inspectedInfo();
            if (info) void applyOp({ op: 'removeNode', path: info.node.path });
          }}
          onOpenIde={() => void openIde()}
        />
      </Show>

      <Show when={inlineEdit()}>
        {(ed) => (
          <div
            class="vae-inline-editor"
            data-vae-ui="inline-editor"
            style={{
              top: `${ed().top}px`,
              left: `${ed().left}px`,
              width: `${ed().width}px`,
            }}
          >
            <input
              class="vae-input"
              autofocus
              value={ed().value}
              onInput={(e) => setInlineEdit({ ...ed(), value: e.currentTarget.value })}
              onKeyDown={(e) => {
                if (e.key === 'Enter') {
                  const info = inspectedInfo();
                  const val = e.currentTarget.value;
                  setInlineEdit(null);
                  if (info) void applyOp({ op: 'setText', path: info.node.path, value: val });
                } else if (e.key === 'Escape') {
                  setInlineEdit(null);
                }
              }}
            />
          </div>
        )}
      </Show>

      <Show when={leftOpen()}>
        <div class="vae-drawer vae-drawer--left" data-vae-ui="left-drawer">
          <div class="vae-drawer-header">
            <div class="vae-tabs">
              <button
                type="button"
                class={['vae-tab', { 'vae-tab--active': leftTab() === 'tree' }]}
                onClick={() => setLeftTab('tree')}
              >
                Tree
              </button>
              <button
                type="button"
                class={['vae-tab', { 'vae-tab--active': leftTab() === 'palette' }]}
                onClick={() => setLeftTab('palette')}
              >
                Insert
              </button>
            </div>
            <button type="button" class="vae-btn" onClick={() => setLeftOpen(false)}>
              ×
            </button>
          </div>
          <Show when={leftTab() === 'tree'}>
            <TreePanel
              file={selectedFile()}
              pages={pages()}
              selectedLine={selectedLine()}
              selectedCol={selectedCol()}
              onSelectNode={(file, line, col) => void selectAtCoord(file, line, col)}
            />
          </Show>
          <Show when={leftTab() === 'palette'}>
            <PalettePanel
              items={paletteItems()}
              hasSelection={Boolean(inspectedInfo())}
              onInsert={(snippet, mode) => {
                const info = inspectedInfo();
                if (!info) return;
                if (mode === 'inside') {
                  void applyOp({ op: 'insertChild', path: info.node.path, snippet });
                } else {
                  void applyOp({ op: 'insertSibling', path: info.node.path, snippet, position: mode });
                }
              }}
            />
          </Show>
        </div>
      </Show>

      <Show when={rightOpen()}>
        <InspectorPanel
          file={selectedFile()}
          info={inspectedInfo()}
          framework={props.config.framework}
          usesTailwind={props.config.usesTailwind}
          lastDiff={lastDiff()}
          conflictMessage={conflictMsg()}
          errorMessage={errorMsg()}
          onReloadFromDisk={() => {
            const file = selectedFile();
            const ln = selectedLine();
            const cl = selectedCol();
            if (file && ln && cl) void selectAtCoord(file, ln, cl);
          }}
          onApplyOp={(op) => void applyOp(op)}
          onOpenIde={() => void openIde()}
        />
      </Show>

      <CommandDock
        editMode={editMode()}
        leftOpen={leftOpen()}
        rightOpen={rightOpen()}
        canUndo={canUndo()}
        canRedo={canRedo()}
        viewportId={viewportId()}
        framework={props.config.framework}
        syncStatus={syncStatus()}
        onToggleEditMode={() => setEditMode((v) => !v)}
        onToggleLeft={() => {
          setLeftOpen((v) => !v);
          void loadPaletteIfNeeded();
        }}
        onToggleRight={() => setRightOpen((v) => !v)}
        onUndo={() => void handleUndo()}
        onRedo={() => void handleRedo()}
        onChangeViewport={applyViewport}
      />

      <Show when={confirmState()}>
        {(c) => (
          <div class="vae-modal-backdrop" data-vae-ui="confirm-modal">
            <div class="vae-modal">
              <div class="vae-section-title">
                <span>Confirm Agent Action</span>
              </div>
              <p style={{ margin: '0 0 12px 0' }}>{c().message}</p>
              <div class="vae-row" style={{ 'justify-content': 'flex-end' }}>
                <button
                  type="button"
                  class="vae-btn"
                  data-vae-confirm="cancel"
                  onClick={() => {
                    const resolve = c().resolve;
                    setConfirmState(null);
                    resolve(false);
                  }}
                >
                  Cancel
                </button>
                <button
                  type="button"
                  class="vae-btn vae-btn--danger"
                  data-vae-confirm="approve"
                  onClick={() => {
                    const resolve = c().resolve;
                    setConfirmState(null);
                    resolve(true);
                  }}
                >
                  Approve
                </button>
              </div>
            </div>
          </div>
        )}
      </Show>
    </div>
  );
}
