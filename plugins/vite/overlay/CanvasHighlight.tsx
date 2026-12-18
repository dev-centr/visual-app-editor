import { Show } from 'solid-js';

export interface BoxRect {
  top: number;
  left: number;
  width: number;
  height: number;
  tag: string;
  source: string;
}

export interface CanvasHighlightProps {
  hover: BoxRect | null;
  selected: BoxRect | null;
  canMoveUp: boolean;
  canMoveDown: boolean;
  hasParent: boolean;
  onSelectParent: () => void;
  onMoveUp: () => void;
  onMoveDown: () => void;
  onDuplicate: () => void;
  onWrap: () => void;
  onDelete: () => void;
  onOpenIde: () => void;
}

export function CanvasHighlight(props: CanvasHighlightProps) {
  return (
    <>
      <Show when={props.hover}>
        {(h) => (
          <>
            <div
              class="vae-hover-box"
              style={{
                top: `${h().top}px`,
                left: `${h().left}px`,
                width: `${h().width}px`,
                height: `${h().height}px`,
              }}
            />
            <div
              class="vae-badge vae-badge--hover"
              style={{
                top: `${Math.max(4, h().top - 22)}px`,
                left: `${Math.max(4, h().left)}px`,
              }}
            >
              <span>&lt;{h().tag}&gt;</span>
              <span>{h().source}</span>
            </div>
          </>
        )}
      </Show>

      <Show when={props.selected}>
        {(s) => (
          <>
            <div
              class="vae-select-box"
              data-vae-ui="selection-box"
              style={{
                top: `${s().top}px`,
                left: `${s().left}px`,
                width: `${s().width}px`,
                height: `${s().height}px`,
              }}
            />
            <div
              class="vae-badge vae-badge--select"
              style={{
                top: `${Math.max(4, s().top - 22)}px`,
                left: `${Math.max(4, s().left)}px`,
              }}
            >
              <span>&lt;{s().tag}&gt;</span>
              <span>{s().source}</span>
            </div>
            <div
              class="vae-quickbar"
              data-vae-ui="quickbar"
              style={{
                top: `${Math.min(window.innerHeight - 96, s().top + s().height + 6)}px`,
                left: `${Math.max(12, Math.min(window.innerWidth - 360, s().left))}px`,
              }}
            >
              <Show when={props.hasParent}>
                <button type="button" onClick={props.onSelectParent} title="Select parent">
                  Parent
                </button>
              </Show>
              <button type="button" disabled={!props.canMoveUp} onClick={props.onMoveUp} title="Move up">
                ↑
              </button>
              <button type="button" disabled={!props.canMoveDown} onClick={props.onMoveDown} title="Move down">
                ↓
              </button>
              <button type="button" onClick={props.onDuplicate} title="Duplicate element">
                Dup
              </button>
              <button type="button" onClick={props.onWrap} title="Wrap in container">
                Wrap
              </button>
              <button type="button" class="danger" onClick={props.onDelete} title="Delete element">
                Del
              </button>
              <button type="button" onClick={props.onOpenIde} title="Open in IDE">
                IDE
              </button>
            </div>
          </>
        )}
      </Show>
    </>
  );
}
