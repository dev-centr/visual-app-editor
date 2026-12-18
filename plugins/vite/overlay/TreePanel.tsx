import { For, Show } from 'solid-js';
import type { PageInfo, TreeNode } from '@devcentr/vae-solid-adapter';

export interface TreePanelProps {
  file: string | null;
  pages: PageInfo[];
  selectedLine: number | null;
  selectedCol: number | null;
  onSelectNode: (file: string, line: number, col: number) => void;
}

interface FlatRow {
  node: TreeNode;
  depth: number;
}

function flattenTree(node: TreeNode, depth = 0, out: FlatRow[] = []): FlatRow[] {
  out.push({ node, depth });
  for (const child of node.children) {
    flattenTree(child, depth + 1, out);
  }
  return out;
}

export function TreePanel(props: TreePanelProps) {
  return (
    <div class="vae-scroll" data-vae-ui="tree-panel">
      <Show
        when={props.pages.length > 0 && props.file}
        fallback={<div class="vae-tree-text">Click any element on the page to inspect its component tree.</div>}
      >
        <div class="vae-section-title">
          <span>{props.file}</span>
        </div>
        <For each={props.pages}>
          {(page) => {
            const rows = () => (page.root ? flattenTree(page.root) : []);
            return (
              <div class="vae-section">
                <div class="vae-section-title">
                  <span>{page.name}</span>
                </div>
                <For each={rows()}>
                  {(row) => {
                    const isActive = () =>
                      row.node.line === props.selectedLine && row.node.col === props.selectedCol;
                    return (
                      <div
                        class={['vae-tree-row', { 'vae-tree-row--active': isActive() }]}
                        style={{ 'padding-left': `${6 + row.depth * 12}px` }}
                        onClick={() => {
                          if (props.file && row.node.line && row.node.col) {
                            props.onSelectNode(props.file, row.node.line, row.node.col);
                          }
                        }}
                      >
                        <span class="vae-tree-tag">&lt;{row.node.type}&gt;</span>
                        <Show when={row.node.text}>
                          {(txt) => <span class="vae-tree-text">"{txt()}"</span>}
                        </Show>
                      </div>
                    );
                  }}
                </For>
              </div>
            );
          }}
        </For>
      </Show>
    </div>
  );
}
