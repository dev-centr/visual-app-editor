import { For } from 'solid-js';
import { DEVICE_VIEWPORTS, type DeviceViewportPreset } from '../src/types.js';

export interface CommandDockProps {
  editMode: boolean;
  leftOpen: boolean;
  rightOpen: boolean;
  canUndo: boolean;
  canRedo: boolean;
  viewportId: string;
  framework: string;
  syncStatus: string;
  onToggleEditMode: () => void;
  onToggleLeft: () => void;
  onToggleRight: () => void;
  onUndo: () => void;
  onRedo: () => void;
  onChangeViewport: (preset: DeviceViewportPreset) => void;
}

export function CommandDock(props: CommandDockProps) {
  return (
    <div class="vae-dock" data-vae-ui="dock">
      <div class="vae-brand">
        <span class={['vae-dot', { 'vae-dot--active': props.editMode }]} />
        <span>VAE</span>
        <span class="vae-status-pill">{props.framework}</span>
      </div>

      <button
        type="button"
        data-vae-action="toggle-edit"
        class={['vae-btn', { 'vae-btn--primary': props.editMode }]}
        onClick={props.onToggleEditMode}
        title="Toggle Edit Mode (Alt+Shift+V)"
      >
        {props.editMode ? 'Editing' : 'Inspect'}
      </button>

      <button
        type="button"
        data-vae-action="toggle-left"
        class={['vae-btn', { 'vae-btn--primary': props.leftOpen }]}
        onClick={props.onToggleLeft}
      >
        Tree / Insert
      </button>

      <button
        type="button"
        data-vae-action="toggle-right"
        class={['vae-btn', { 'vae-btn--primary': props.rightOpen }]}
        onClick={props.onToggleRight}
      >
        Inspector
      </button>

      <select
        class="vae-select"
        aria-label="Device viewport"
        value={props.viewportId}
        onChange={(e) => {
          const id = e.currentTarget.value;
          const preset = DEVICE_VIEWPORTS.find((v) => v.id === id) ?? DEVICE_VIEWPORTS[0];
          props.onChangeViewport(preset);
        }}
      >
        <For each={DEVICE_VIEWPORTS}>
          {(v) => <option value={v.id}>{v.label}</option>}
        </For>
      </select>

      <button
        type="button"
        data-vae-action="undo"
        class="vae-btn"
        disabled={!props.canUndo}
        onClick={props.onUndo}
        title="Undo (Ctrl+Z)"
      >
        Undo
      </button>
      <button
        type="button"
        data-vae-action="redo"
        class="vae-btn"
        disabled={!props.canRedo}
        onClick={props.onRedo}
        title="Redo (Ctrl+Y)"
      >
        Redo
      </button>

      <span class="vae-status-pill" data-vae-status="sync">
        {props.syncStatus}
      </span>
    </div>
  );
}
