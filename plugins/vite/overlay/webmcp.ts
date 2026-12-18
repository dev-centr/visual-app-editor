import type { EditOp } from '@devcentr/vae-solid-adapter';

export interface WebMcpToolDef {
  name: string;
  description: string;
  inputSchema: Record<string, unknown>;
  execute: (args: Record<string, unknown>) => Promise<unknown> | unknown;
}

interface ModelContextLike {
  registerTool?: (tool: WebMcpToolDef) => void | (() => void);
  unregisterTool?: (name: string) => void;
}

export interface WebMcpBridgeHost {
  getState: () => {
    editMode: boolean;
    open: boolean;
    selectedSource: string | null;
    framework: string;
    usesTailwind: boolean;
  };
  listElements: (limit?: number) => { source: string; tag: string; text: string }[];
  selectBySource: (source: string) => Promise<unknown>;
  applyEdit: (source: string, op: EditOp, provenance: 'agent') => Promise<unknown>;
  confirmDestructive: (description: string) => Promise<boolean>;
}

const DESTRUCTIVE_OPS = new Set(['removeNode', 'replaceSource']);

/**
 * Registers mandatory WebMCP (`document.modelContext`) tools behind strict
 * feature detection (never using deprecated `navigator.modelContext`).
 * Destructive edits are gated behind explicit human confirmation, and all
 * agent mutations carry `provenance: 'agent'`.
 */
export function registerVaeWebMcpTools(host: WebMcpBridgeHost): () => void {
  if (typeof document === 'undefined') return () => {};
  const ctx = (document as unknown as { modelContext?: ModelContextLike }).modelContext;
  if (!ctx || typeof ctx.registerTool !== 'function') {
    return () => {};
  }

  const disposers: (() => void)[] = [];
  const register = (tool: WebMcpToolDef) => {
    try {
      const res = ctx.registerTool!(tool);
      if (typeof res === 'function') {
        disposers.push(res);
      } else if (typeof ctx.unregisterTool === 'function') {
        disposers.push(() => ctx.unregisterTool!(tool.name));
      }
    } catch {
      /* ignore duplicate registration */
    }
  };

  register({
    name: 'vae_get_state',
    description: 'Inspect current Visual App Editor overlay mode, selected source element, and detected framework.',
    inputSchema: { type: 'object', properties: {} },
    execute: () => host.getState(),
  });

  register({
    name: 'vae_list_elements',
    description: 'List rendered DOM elements tagged with data-vae-source (file:line:col), tag name, and text preview.',
    inputSchema: {
      type: 'object',
      properties: {
        limit: { type: 'number', description: 'Maximum number of elements to return (default 50).' },
      },
    },
    execute: (args) => host.listElements(typeof args?.limit === 'number' ? args.limit : 50),
  });

  register({
    name: 'vae_select_element',
    description: 'Select an element by its data-vae-source coordinate ("file:line:col") and inspect its AST node.',
    inputSchema: {
      type: 'object',
      required: ['source'],
      properties: {
        source: { type: 'string', description: 'Coordinate string in the form file:line:col.' },
      },
    },
    execute: async (args) => {
      const source = String(args?.source ?? '');
      return host.selectBySource(source);
    },
  });

  register({
    name: 'vae_apply_edit',
    description:
      'Apply an AST edit operation to a source-tagged JSX element on disk. Destructive operations (removeNode, replaceSource) require human confirmation.',
    inputSchema: {
      type: 'object',
      required: ['source', 'op'],
      properties: {
        source: { type: 'string', description: 'Target coordinate file:line:col.' },
        op: { type: 'object', description: 'EditOp object (e.g. setText, updateClassTokens, updateStyleProps, insertChild, removeNode).' },
      },
    },
    execute: async (args) => {
      const source = String(args?.source ?? '');
      const op = args?.op as EditOp | undefined;
      if (!op || typeof op !== 'object' || !op.op) {
        return { ok: false, error: 'Missing valid op object' };
      }
      if (DESTRUCTIVE_OPS.has(op.op)) {
        const approved = await host.confirmDestructive(`Allow AI agent to execute ${op.op} on ${source}?`);
        if (!approved) {
          return { ok: false, cancelled: true, error: 'Human confirmation declined for destructive action' };
        }
      }
      return host.applyEdit(source, op, 'agent');
    },
  });

  return () => {
    for (const d of disposers) {
      try {
        d();
      } catch {
        /* ignore */
      }
    }
  };
}
