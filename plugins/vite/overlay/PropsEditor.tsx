import { createSignal, For, Show } from 'solid-js';
import type { EditOp, TreeNode } from '@devcentr/vae-solid-adapter';

export interface PropsEditorProps {
  node: TreeNode;
  onApplyOp: (op: EditOp) => void;
}

export function PropsEditor(props: PropsEditorProps) {
  const [newName, setNewName] = createSignal('');
  const [newValue, setNewValue] = createSignal('');

  const namedArgs = () => props.node.args.filter((a) => Boolean(a.name));

  return (
    <div data-vae-ui="props-editor">
      <div class="vae-section-title">
        <span>JSX Props</span>
      </div>
      <Show when={namedArgs().length === 0}>
        <div class="vae-tree-text" style={{ 'margin-bottom': '8px' }}>
          No attributes on &lt;{props.node.type}&gt; yet.
        </div>
      </Show>

      <For each={namedArgs()}>
        {(arg) => (
          <div class="vae-field">
            <div class="vae-field-label">
              <span class="vae-input--mono">{arg.name}</span>
              <button
                type="button"
                class="vae-btn vae-btn--danger"
                style={{ padding: '1px 5px', 'font-size': '10px' }}
                onClick={() =>
                  props.onApplyOp({
                    op: 'removeArgument',
                    path: props.node.path,
                    name: arg.name!,
                  })
                }
              >
                Remove
              </button>
            </div>
            <input
              class="vae-input vae-input--mono"
              value={arg.source}
              onChange={(e) =>
                props.onApplyOp({
                  op: 'setArgument',
                  path: props.node.path,
                  name: arg.name!,
                  value: e.currentTarget.value,
                })
              }
            />
          </div>
        )}
      </For>

      <div class="vae-section-title" style={{ 'margin-top': '10px' }}>
        <span>Add Prop</span>
      </div>
      <div class="vae-row">
        <input
          class="vae-input vae-input--mono"
          placeholder="prop name"
          value={newName()}
          onInput={(e) => setNewName(e.currentTarget.value)}
        />
        <input
          class="vae-input vae-input--mono"
          placeholder='"value" or {expr}'
          value={newValue()}
          onInput={(e) => setNewValue(e.currentTarget.value)}
        />
        <button
          type="button"
          class="vae-btn vae-btn--primary"
          onClick={() => {
            const name = newName().trim();
            const value = newValue().trim();
            if (!name || !value) return;
            setNewName('');
            setNewValue('');
            props.onApplyOp({ op: 'setArgument', path: props.node.path, name, value });
          }}
        >
          Set
        </button>
      </div>
    </div>
  );
}
