import type {
  EditOp,
  LocatedNodeInfo,
  PageInfo,
  PatchDiff,
  WidgetSpec,
} from '@devcentr/vae-solid-adapter';

export type FrameworkKind = 'solid' | 'react' | 'unknown';

export interface VaeViteOptions {
  /** Enable or disable the visual editor plugin (default: true). */
  enabled?: boolean;
  /** Open the overlay drawers automatically on page load (default: false). */
  defaultOpen?: boolean;
  /** Base URL path for overlay assets and HTTP API (default: '/__vae'). */
  basePath?: string;
  /** Keyboard shortcut descriptor for toggling edit mode (default: 'Alt+Shift+V'). */
  shortcut?: string;
  /** Auto-detected from package.json if omitted ('solid' | 'react'). */
  framework?: 'solid' | 'react';
  /** Format patched files with dprint or biome if available on PATH (default: false). */
  formatOnWrite?: boolean;
  /** Override editor URI scheme for "Open in IDE" (default: 'vscode://file/{file}:{line}:{col}'). */
  ideUrlTemplate?: string;
  /** Extra file extensions to instrument (default: ['.tsx', '.jsx']). */
  extensions?: string[];
  /** Directories to exclude from source tagging (default: ['node_modules', 'dist']). */
  exclude?: string[];
}

export interface InspectResult {
  ok: true;
  file: string;
  line: number;
  col: number;
  hash: string;
  mtimeMs: number;
  framework: FrameworkKind;
  usesTailwind: boolean;
  pages: PageInfo[];
  info: LocatedNodeInfo;
}

export interface FileTreeResult {
  ok: true;
  file: string;
  hash: string;
  mtimeMs: number;
  pages: PageInfo[];
  source: string;
}

export interface PaletteResult {
  ok: true;
  framework: FrameworkKind;
  usesTailwind: boolean;
  items: WidgetSpec[];
}

export interface EditRequest {
  file: string;
  line?: number;
  col?: number;
  page?: string;
  baseHash: string;
  op: EditOp;
  provenance?: 'human' | 'agent';
}

export interface EditSuccess {
  ok: true;
  file: string;
  hash: string;
  mtimeMs: number;
  diff: PatchDiff;
  pages: PageInfo[];
  info?: LocatedNodeInfo;
  canUndo: boolean;
  canRedo: boolean;
  provenance: 'human' | 'agent';
}

export interface EditConflict {
  ok: false;
  conflict: true;
  error: string;
  file: string;
  currentHash: string;
  currentMtimeMs: number;
  pages: PageInfo[];
  info?: LocatedNodeInfo;
}

export interface EditFailure {
  ok: false;
  conflict?: false;
  error: string;
}

export type EditResponse = EditSuccess | EditConflict | EditFailure;

export interface UndoRedoRequest {
  file: string;
  baseHash?: string;
  line?: number;
  col?: number;
}

export interface ExternalChangeEvent {
  file: string;
  hash: string;
  mtimeMs: number;
  pages: PageInfo[];
  source: 'external';
}

export interface DeviceViewportPreset {
  id: string;
  label: string;
  mode: 'full' | 'phone' | 'tablet' | 'desktop' | 'web';
  width: number | null;
  height: number | null;
}

export const DEVICE_VIEWPORTS: DeviceViewportPreset[] = [
  { id: 'full', label: 'Responsive (Full)', mode: 'full', width: null, height: null },
  { id: 'phone', label: 'Phone 390×844', mode: 'phone', width: 390, height: 844 },
  { id: 'tablet', label: 'Tablet 820×1180', mode: 'tablet', width: 820, height: 1180 },
  { id: 'desktop', label: 'Desktop 1280×800', mode: 'desktop', width: 1280, height: 800 },
  { id: 'web', label: 'Web 1440×900', mode: 'web', width: 1440, height: 900 },
];
