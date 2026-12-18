import { createMemo, createSignal, For, Show } from 'solid-js';
import type { WidgetSpec } from '@devcentr/vae-solid-adapter';

export interface PalettePanelProps {
  items: WidgetSpec[];
  hasSelection: boolean;
  onInsert: (snippet: string, mode: 'inside' | 'before' | 'after') => void;
}

export function PalettePanel(props: PalettePanelProps) {
  const [query, setQuery] = createSignal('');
  const [mode, setMode] = createSignal<'inside' | 'before' | 'after'>('inside');

  const filtered = createMemo(() => {
    const q = query().trim().toLowerCase();
    if (!q) return props.items;
    return props.items.filter(
      (it) =>
        it.class.toLowerCase().includes(q) ||
        (it.category ?? '').toLowerCase().includes(q) ||
        (it.doc ?? '').toLowerCase().includes(q),
    );
  });

  const buildSnippet = (spec: WidgetSpec) => spec.snippet ?? `<${spec.class} />`;

  return (
    <div class="vae-scroll" data-vae-ui="palette-panel">
      <div class="vae-field">
        <input
          class="vae-input"
          placeholder="Filter elements & project components..."
          value={query()}
          onInput={(e) => setQuery(e.currentTarget.value)}
        />
      </div>
      <div class="vae-row" style={{ 'margin-bottom': '10px' }}>
        <span class="vae-tree-text">Insert:</span>
        <For each={['inside', 'before', 'after'] as const}>
          {(m) => (
            <button
              type="button"
              class={['vae-btn', { 'vae-btn--primary': mode() === m }]}
              onClick={() => setMode(m)}
            >
              {m}
            </button>
          )}
        </For>
      </div>

      <Show when={!props.hasSelection}>
        <div class="vae-banner vae-banner--info">Select a target element on the page first.</div>
      </Show>

      <For each={filtered()}>
        {(spec) => (
          <div class="vae-palette-item">
            <div>
              <div class="vae-palette-name">{spec.class}</div>
              <div class="vae-palette-cat">
                {spec.category ?? 'Element'} · {spec.toolkit}
              </div>
            </div>
            <button
              type="button"
              class="vae-btn"
              data-vae-insert={spec.class}
              disabled={!props.hasSelection}
              onClick={() => props.onInsert(buildSnippet(spec), mode())}
            >
              + Add
            </button>
          </div>
        )}
      </For>
    </div>
  );
}
