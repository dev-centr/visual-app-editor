import { createMemo, createSignal, For, Show } from 'solid-js';
import type { EditOp, TreeNode } from '@devcentr/vae-solid-adapter';

export interface StyleEditorProps {
  node: TreeNode;
  framework: string;
  usesTailwind: boolean;
  onApplyOp: (op: EditOp) => void;
}

function extractClassTokens(node: TreeNode): string[] {
  const attr = node.args.find((a) => a.name === 'class' || a.name === 'className');
  if (!attr) return [];
  const raw = attr.source.trim();
  const strMatch = /^["'`]([\s\S]*)["'`]$/.exec(raw);
  if (strMatch) {
    return strMatch[1].split(/\s+/).filter(Boolean);
  }
  const arrMatch = /^\{\s*\[\s*["'`]([^"'`]*)["'`]/.exec(raw);
  if (arrMatch) {
    return arrMatch[1].split(/\s+/).filter(Boolean);
  }
  return [];
}

function extractInlineStyleMap(node: TreeNode): Record<string, string> {
  const attr = node.args.find((a) => a.name === 'style');
  if (!attr) return {};
  const raw = attr.source.trim();
  const map: Record<string, string> = {};

  const strMatch = /^["']([\s\S]*)["']$/.exec(raw);
  if (strMatch) {
    for (const part of strMatch[1].split(';')) {
      const idx = part.indexOf(':');
      if (idx > 0) {
        map[part.slice(0, idx).trim()] = part.slice(idx + 1).trim();
      }
    }
    return map;
  }

  const objMatch = /^\{\s*\{([\s\S]*)\}\s*\}$/.exec(raw);
  if (objMatch) {
    const pairRe = /(['"]?[\w-]+['"]?)\s*:\s*(['"][^'"]*['"]|[^,}]+)/g;
    let m: RegExpExecArray | null;
    while ((m = pairRe.exec(objMatch[1])) !== null) {
      const k = m[1].replace(/^['"]|['"]$/g, '');
      const v = m[2].trim().replace(/^['"]|['"]$/g, '');
      map[k] = v;
    }
  }
  return map;
}

export function StyleEditor(props: StyleEditorProps) {
  const [mode, setMode] = createSignal<'classes' | 'style'>(props.usesTailwind ? 'classes' : 'classes');
  const [classInput, setClassInput] = createSignal('');
  const [styleKey, setStyleKey] = createSignal('');
  const [styleVal, setStyleVal] = createSignal('');

  const classAttrName = () => (props.framework === 'react' ? 'className' : 'class');
  const tokens = createMemo(() => extractClassTokens(props.node));
  const styleMap = createMemo(() => extractInlineStyleMap(props.node));

  const addClasses = () => {
    const next = classInput()
      .split(/\s+/)
      .map((s) => s.trim())
      .filter(Boolean);
    if (next.length === 0) return;
    setClassInput('');
    props.onApplyOp({
      op: 'updateClassTokens',
      path: props.node.path,
      add: next,
      attrName: classAttrName(),
    });
  };

  const applyInlineStyle = (k: string, v: string) => {
    const key = k.trim();
    if (!key) return;
    props.onApplyOp({
      op: 'updateStyleProps',
      path: props.node.path,
      set: { [key]: v.trim() },
      format: 'object',
    });
  };

  return (
    <div>
      <div class="vae-section-title">
        <span>Styling</span>
        <div class="vae-tabs">
          <button
            type="button"
            class={['vae-tab', { 'vae-tab--active': mode() === 'classes' }]}
            onClick={() => setMode('classes')}
          >
            Classes
          </button>
          <button
            type="button"
            class={['vae-tab', { 'vae-tab--active': mode() === 'style' }]}
            onClick={() => setMode('style')}
          >
            Inline CSS
          </button>
        </div>
      </div>

      <Show when={mode() === 'classes'}>
        <div class="vae-chips">
          <For each={tokens()}>
            {(tok) => (
              <span class="vae-chip">
                <span>{tok}</span>
                <button
                  type="button"
                  aria-label={`Remove class ${tok}`}
                  onClick={() =>
                    props.onApplyOp({
                      op: 'updateClassTokens',
                      path: props.node.path,
                      remove: [tok],
                      attrName: classAttrName(),
                    })
                  }
                >
                  ×
                </button>
              </span>
            )}
          </For>
        </div>
        <div class="vae-row" style={{ 'margin-bottom': '8px' }}>
          <input
            class="vae-input vae-input--mono"
            data-vae-input="add-class"
            placeholder="Add class (e.g. p-6, flex-col)..."
            value={classInput()}
            onInput={(e) => setClassInput(e.currentTarget.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter') addClasses();
            }}
          />
          <button type="button" class="vae-btn vae-btn--primary" data-vae-action="add-class" onClick={addClasses}>
            Add
          </button>
        </div>

        <div class="vae-grid-2">
          <div class="vae-field">
            <span class="vae-field-label">Display</span>
            <select
              class="vae-select"
              onChange={(e) => {
                if (e.currentTarget.value) {
                  props.onApplyOp({
                    op: 'updateClassTokens',
                    path: props.node.path,
                    add: [e.currentTarget.value],
                    attrName: classAttrName(),
                  });
                }
              }}
            >
              <option value="">Set display...</option>
              <option value="block">block</option>
              <option value="flex">flex</option>
              <option value="inline-flex">inline-flex</option>
              <option value="grid">grid</option>
              <option value="hidden">hidden</option>
            </select>
          </div>
          <div class="vae-field">
            <span class="vae-field-label">Padding</span>
            <select
              class="vae-select"
              onChange={(e) => {
                if (e.currentTarget.value) {
                  props.onApplyOp({
                    op: 'updateClassTokens',
                    path: props.node.path,
                    add: [e.currentTarget.value],
                    attrName: classAttrName(),
                  });
                }
              }}
            >
              <option value="">Set padding...</option>
              <option value="p-0">p-0</option>
              <option value="p-2">p-2</option>
              <option value="p-4">p-4</option>
              <option value="p-6">p-6</option>
              <option value="p-8">p-8</option>
            </select>
          </div>
        </div>
      </Show>

      <Show when={mode() === 'style'}>
        <For each={Object.entries(styleMap())}>
          {([k, v]) => (
            <div class="vae-row" style={{ 'margin-bottom': '6px' }}>
              <span class="vae-input--mono" style={{ width: '110px', 'flex-shrink': '0' }}>
                {k}
              </span>
              <input
                class="vae-input vae-input--mono"
                value={v}
                onChange={(e) => applyInlineStyle(k, e.currentTarget.value)}
              />
              <button
                type="button"
                class="vae-btn vae-btn--danger"
                onClick={() =>
                  props.onApplyOp({
                    op: 'updateStyleProps',
                    path: props.node.path,
                    remove: [k],
                  })
                }
              >
                ×
              </button>
            </div>
          )}
        </For>

        <div class="vae-row" style={{ 'margin-top': '6px' }}>
          <input
            class="vae-input vae-input--mono"
            data-vae-input="style-key"
            placeholder="property (e.g. padding)"
            value={styleKey()}
            onInput={(e) => setStyleKey(e.currentTarget.value)}
          />
          <input
            class="vae-input vae-input--mono"
            data-vae-input="style-value"
            placeholder="value (e.g. 24px)"
            value={styleVal()}
            onInput={(e) => setStyleVal(e.currentTarget.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && styleKey().trim()) {
                applyInlineStyle(styleKey(), styleVal());
                setStyleKey('');
                setStyleVal('');
              }
            }}
          />
          <button
            type="button"
            class="vae-btn vae-btn--primary"
            data-vae-action="set-style"
            onClick={() => {
              if (!styleKey().trim()) return;
              applyInlineStyle(styleKey(), styleVal());
              setStyleKey('');
              setStyleVal('');
            }}
          >
            Set
          </button>
        </div>
      </Show>
    </div>
  );
}
