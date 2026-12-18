import { createEffect, createSignal, Show } from 'solid-js';
import type { EditOp, LocatedNodeInfo, PatchDiff } from '@devcentr/vae-solid-adapter';
import { PropsEditor } from './PropsEditor.js';
import { SourcePreview } from './SourcePreview.js';
import { StyleEditor } from './StyleEditor.js';

export interface InspectorPanelProps {
  file: string | null;
  info: LocatedNodeInfo | null;
  framework: string;
  usesTailwind: boolean;
  lastDiff: PatchDiff | null;
  conflictMessage: string | null;
  errorMessage: string | null;
  onReloadFromDisk: () => void;
  onApplyOp: (op: EditOp) => void;
  onOpenIde: () => void;
}

export function InspectorPanel(props: InspectorPanelProps) {
  const [tab, setTab] = createSignal<'visual' | 'props' | 'source'>('visual');
  const [textDraft, setTextDraft] = createSignal('');

  createEffect(
    () => props.info?.node.text ?? '',
    (val) => {
      setTextDraft(val);
    },
  );

  const commitText = () => {
    const info = props.info;
    if (!info) return;
    if (textDraft() === (info.node.text ?? '')) return;
    props.onApplyOp({ op: 'setText', path: info.node.path, value: textDraft() });
  };

  return (
    <div class="vae-drawer vae-drawer--right" data-vae-ui="inspector-drawer">
      <div class="vae-drawer-header">
        <div class="vae-tabs">
          <button
            type="button"
            class={['vae-tab', { 'vae-tab--active': tab() === 'visual' }]}
            onClick={() => setTab('visual')}
          >
            Visual
          </button>
          <button
            type="button"
            class={['vae-tab', { 'vae-tab--active': tab() === 'props' }]}
            onClick={() => setTab('props')}
          >
            Props
          </button>
          <button
            type="button"
            class={['vae-tab', { 'vae-tab--active': tab() === 'source' }]}
            onClick={() => setTab('source')}
          >
            Source
          </button>
        </div>
        <Show when={props.info}>
          {(info) => <span class="vae-status-pill">&lt;{info().node.type}&gt;</span>}
        </Show>
      </div>

      <div class="vae-scroll">
        <Show when={props.conflictMessage}>
          {(msg) => (
            <div class="vae-banner vae-banner--warn" data-vae-ui="conflict-banner">
              <div>{msg()}</div>
              <button
                type="button"
                class="vae-btn"
                style={{ 'margin-top': '6px' }}
                onClick={props.onReloadFromDisk}
              >
                Reload from disk
              </button>
            </div>
          )}
        </Show>

        <Show when={props.errorMessage}>
          {(msg) => (
            <div class="vae-banner vae-banner--error" data-vae-ui="error-banner">
              {msg()}
            </div>
          )}
        </Show>

        <Show
          when={props.info && props.file ? { info: props.info, file: props.file } : null}
          fallback={
            <div class="vae-tree-text">
              Enable Edit mode (or press {`Alt+Shift+V`}) and click any element to inspect and edit its `.tsx` source directly.
            </div>
          }
        >
          {(sel) => (
            <>
              <Show when={tab() === 'visual'}>
                <div class="vae-section">
                  <div class="vae-section-title">
                    <span>Content</span>
                    <span class="vae-input--mono">
                      :{sel().info.node.line}:{sel().info.node.col}
                    </span>
                  </div>
                  <Show when={sel().info.node.isDynamicText}>
                    <div class="vae-banner vae-banner--warn">
                      Contains reactive <code>{'{expr}'}</code> binding. Editing static text preserves surrounding code only if literal.
                    </div>
                  </Show>
                  <div class="vae-field">
                    <label class="vae-field-label">Text Content</label>
                    <div class="vae-row">
                      <input
                        class="vae-input"
                        data-vae-input="text"
                        value={textDraft()}
                        onInput={(e) => setTextDraft(e.currentTarget.value)}
                        onKeyDown={(e) => {
                          if (e.key === 'Enter') commitText();
                        }}
                      />
                      <button
                        type="button"
                        class="vae-btn vae-btn--primary"
                        data-vae-action="apply-text"
                        onClick={commitText}
                      >
                        Apply
                      </button>
                    </div>
                  </div>
                </div>

                <div class="vae-section">
                  <StyleEditor
                    node={sel().info.node}
                    framework={props.framework}
                    usesTailwind={props.usesTailwind}
                    onApplyOp={props.onApplyOp}
                  />
                </div>
              </Show>

              <Show when={tab() === 'props'}>
                <PropsEditor node={sel().info.node} onApplyOp={props.onApplyOp} />
              </Show>

              <Show when={tab() === 'source'}>
                <SourcePreview
                  file={sel().file}
                  info={sel().info}
                  lastDiff={props.lastDiff}
                  onOpenIde={props.onOpenIde}
                />
              </Show>
            </>
          )}
        </Show>
      </div>
    </div>
  );
}
