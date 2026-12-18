// Wire shapes shared with vae_core and extended for live Vite AST editing.

export interface ArgInfo {
  name?: string;
  source: string;
}

export interface TreeNode {
  type: string;
  path: number[];
  slot?: string;
  args: ArgInfo[];
  children: TreeNode[];
  offset: number;
  end: number;
  line?: number;
  col?: number;
  text?: string;
  isDynamicText?: boolean;
}

export interface PageInfo {
  name: string;
  file: string;
  kind: string;
  root?: TreeNode;
}

export type EditOp =
  | { op: 'setArgument'; path: number[]; name: string; value: string }
  | { op: 'removeArgument'; path: number[]; name: string }
  | { op: 'setPositional'; path: number[]; index: number; value: string }
  | { op: 'setText'; path: number[]; value: string }
  | { op: 'insertChild'; path: number[]; snippet: string; index?: number | null }
  | { op: 'insertSibling'; path: number[]; snippet: string; position: 'before' | 'after' }
  | { op: 'duplicateNode'; path: number[] }
  | { op: 'removeNode'; path: number[] }
  | { op: 'wrapNode'; path: number[]; wrapper: string; slot?: string; extraArgs?: string }
  | { op: 'moveInList'; path: number[]; delta: number }
  | {
      op: 'updateClassTokens';
      path: number[];
      add?: string[];
      remove?: string[];
      replaceGroups?: Record<string, string>;
      attrName?: 'class' | 'className';
    }
  | {
      op: 'updateStyleProps';
      path: number[];
      set?: Record<string, string>;
      remove?: string[];
      format?: 'object' | 'string';
    }
  | { op: 'replaceSource'; text: string };

export interface WidgetParam {
  name: string;
  type: string;
  named?: boolean;
  required?: boolean;
  default?: string;
}

export interface WidgetSpec {
  class: string;
  toolkit: string;
  params: WidgetParam[];
  doc?: string;
  category?: string;
  snippet?: string;
}

export interface ToolkitManifest {
  id: string;
  name: string;
  package: string;
  import: string;
  adapter: string;
}

export interface SourceLocation {
  file: string;
  line: number;
  col: number;
}

export interface PatchDiff {
  startLine: number;
  endLine: number;
  before: string;
  after: string;
}

export interface LocatedNodeInfo {
  page: string | null;
  path: number[] | null;
  node: TreeNode;
  ancestors: { type: string; line: number; col: number }[];
  sourceExcerpt: string;
  excerptStartLine: number;
}

export class SourceEditError extends Error {}
