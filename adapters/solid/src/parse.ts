import ts from 'typescript';
import type { ArgInfo, LocatedNodeInfo, PageInfo, TreeNode } from './model.js';

export type JsxNode = ts.JsxElement | ts.JsxSelfClosingElement | ts.JsxFragment;

export function parseSource(file: string, source: string): ts.SourceFile {
  const kind = /\.tsx$/i.test(file)
    ? ts.ScriptKind.TSX
    : /\.ts$/i.test(file)
      ? ts.ScriptKind.TS
      : /\.jsx$/i.test(file)
        ? ts.ScriptKind.JSX
        : ts.ScriptKind.JS;
  return ts.createSourceFile(file, source, ts.ScriptTarget.Latest, true, kind);
}

export function isJsxNode(n: ts.Node): n is JsxNode {
  return ts.isJsxElement(n) || ts.isJsxSelfClosingElement(n) || ts.isJsxFragment(n);
}

function unwrapExpr(e: ts.Expression): ts.Expression {
  while (
    ts.isParenthesizedExpression(e) ||
    ts.isAsExpression(e) ||
    ts.isSatisfiesExpression(e) ||
    ts.isTypeAssertionExpression(e)
  ) {
    e = e.expression;
  }
  return e;
}

/** The first JSX returned by a component body (block `return` or concise arrow). */
function returnedJsx(body: ts.Node | undefined): JsxNode | undefined {
  if (!body) return undefined;
  if (!ts.isBlock(body)) {
    const e = unwrapExpr(body as ts.Expression);
    return isJsxNode(e) ? e : undefined;
  }
  let found: JsxNode | undefined;
  const visit = (n: ts.Node): void => {
    if (found) return;
    if (ts.isFunctionLike(n)) return; // nested callbacks are not the component's own return
    if (ts.isReturnStatement(n) && n.expression) {
      const e = unwrapExpr(n.expression);
      if (isJsxNode(e)) {
        found = e;
        return;
      }
    }
    ts.forEachChild(n, visit);
  };
  ts.forEachChild(body, visit);
  return found;
}

const isComponentName = (s: string) => /^[A-Z]/.test(s);

function hasDefaultModifier(n: ts.Node): boolean {
  return !!(
    ts.canHaveModifiers(n) &&
    ts.getModifiers(n)?.some((m) => m.kind === ts.SyntaxKind.DefaultKeyword)
  );
}

function unwrapWrapperCalls(fn: ts.Node): ts.Node {
  let f = fn;
  // memo(...), forwardRef(...), lazy(...)
  while (ts.isCallExpression(f) && f.arguments.length > 0) {
    f = f.arguments[0];
  }
  return f;
}

/**
 * Finds Solid/JSX components in a source file:
 * - PascalCase function declarations or `export default function ()`
 * - `const Foo = () => ...` / `const Foo: Component<P> = () => ...`
 * - `export default () => <div/>` / `export default function () { return <div/> }`
 * - Wrapper calls (`memo(...)`, `forwardRef(...)`) and class `render()`
 */
export function findComponents(sf: ts.SourceFile): { name: string; root: JsxNode }[] {
  const out: { name: string; root: JsxNode }[] = [];
  const consider = (name: string | undefined, fn: ts.Node | undefined, allowLower = false) => {
    if (!name || !fn) return;
    if (!allowLower && !isComponentName(name)) return;
    const f = unwrapWrapperCalls(fn);
    if (ts.isArrowFunction(f) || ts.isFunctionExpression(f) || ts.isFunctionDeclaration(f)) {
      const root = returnedJsx(f.body);
      if (root) out.push({ name, root });
    }
  };

  for (const st of sf.statements) {
    if (ts.isFunctionDeclaration(st)) {
      const isDef = hasDefaultModifier(st);
      consider(st.name?.text ?? (isDef ? 'Default' : undefined), st, isDef);
    } else if (ts.isVariableStatement(st)) {
      for (const d of st.declarationList.declarations) {
        if (ts.isIdentifier(d.name) && d.initializer) {
          consider(d.name.text, d.initializer);
        }
      }
    } else if (ts.isExportAssignment(st) && !st.isExportEquals) {
      const expr = unwrapExpr(st.expression);
      if (ts.isIdentifier(expr)) {
        // `export default App` already collected via declaration
        continue;
      }
      consider('Default', expr, true);
    } else if (ts.isClassDeclaration(st) && st.name) {
      const render = st.members.find(
        (m): m is ts.MethodDeclaration => ts.isMethodDeclaration(m) && m.name.getText(sf) === 'render',
      );
      const root = returnedJsx(render?.body);
      if (root && isComponentName(st.name.text)) out.push({ name: st.name.text, root });
    }
  }
  return out;
}

export function tagName(n: JsxNode, sf: ts.SourceFile): string {
  if (ts.isJsxFragment(n)) return 'Fragment';
  const tag = ts.isJsxElement(n) ? n.openingElement.tagName : n.tagName;
  return tag.getText(sf);
}

export function attributesOf(n: JsxNode): ts.JsxAttributes | undefined {
  if (ts.isJsxFragment(n)) return undefined;
  return ts.isJsxElement(n) ? n.openingElement.attributes : n.attributes;
}

function collectJsxInExpression(e: ts.Node, out: JsxNode[]): void {
  const expr = ts.isExpression(e) ? unwrapExpr(e) : e;
  if (isJsxNode(expr)) {
    out.push(expr);
    return;
  }
  if (ts.isConditionalExpression(expr)) {
    collectJsxInExpression(expr.whenTrue, out);
    collectJsxInExpression(expr.whenFalse, out);
    return;
  }
  if (ts.isBinaryExpression(expr)) {
    collectJsxInExpression(expr.left, out);
    collectJsxInExpression(expr.right, out);
    return;
  }
  if (ts.isArrowFunction(expr) || ts.isFunctionExpression(expr)) {
    const r = returnedJsx(expr.body);
    if (r) out.push(r);
    return;
  }
  let found: JsxNode | undefined;
  const visit = (n: ts.Node): void => {
    if (found) return;
    if (isJsxNode(n)) {
      found = n;
      return;
    }
    ts.forEachChild(n, visit);
  };
  visit(expr);
  if (found) out.push(found);
}

/** Element children including JSX surfaced inside `{cond && <X/>}`, ternaries, `<For>`/`<Show>` callbacks. */
export function jsxChildren(n: JsxNode): JsxNode[] {
  if (ts.isJsxSelfClosingElement(n)) return [];
  const out: JsxNode[] = [];
  for (const c of n.children) {
    if (isJsxNode(c)) {
      out.push(c);
    } else if (ts.isJsxExpression(c) && c.expression) {
      collectJsxInExpression(c.expression, out);
    }
  }
  return out;
}

function analyzeTextChildren(n: JsxNode, sf: ts.SourceFile): { text?: string; isDynamicText?: boolean } {
  if (ts.isJsxSelfClosingElement(n)) return {};
  const parts: string[] = [];
  let isDynamicText = false;
  for (const c of n.children) {
    if (ts.isJsxText(c)) {
      const t = c.getText(sf).replace(/\s+/g, ' ').trim();
      if (t) parts.push(t);
    } else if (ts.isJsxExpression(c) && c.expression) {
      const expr = unwrapExpr(c.expression);
      if (ts.isStringLiteral(expr) || ts.isNoSubstitutionTemplateLiteral(expr)) {
        parts.push(expr.text);
      } else {
        // Check if this expression produces JSX (conditional/For callback) vs dynamic text/value
        const probe: JsxNode[] = [];
        collectJsxInExpression(expr, probe);
        if (probe.length === 0) {
          isDynamicText = true;
        }
      }
    }
  }
  return {
    text: parts.length ? parts.join(' ') : undefined,
    ...(isDynamicText ? { isDynamicText: true } : {}),
  };
}

export function lineColOf(n: ts.Node, sf: ts.SourceFile): { line: number; col: number } {
  const lc = sf.getLineAndCharacterOfPosition(n.getStart(sf));
  return { line: lc.line + 1, col: lc.character + 1 };
}

export function toTree(n: JsxNode, sf: ts.SourceFile, path: number[] = []): TreeNode {
  const args: ArgInfo[] = [];
  for (const a of attributesOf(n)?.properties ?? []) {
    if (ts.isJsxAttribute(a)) {
      args.push({
        name: a.name.getText(sf),
        source: a.initializer ? a.initializer.getText(sf) : 'true',
      });
    } else {
      args.push({ source: a.getText(sf) });
    }
  }
  const kids = jsxChildren(n);
  const { line, col } = lineColOf(n, sf);
  const { text, isDynamicText } = analyzeTextChildren(n, sf);
  return {
    type: tagName(n, sf),
    path,
    slot: path.length ? 'children' : undefined,
    args,
    children: kids.map((c, i) => toTree(c, sf, [...path, i])),
    offset: n.getStart(sf),
    end: n.getEnd(),
    line,
    col,
    ...(text !== undefined ? { text } : {}),
    ...(isDynamicText ? { isDynamicText: true } : {}),
  };
}

export function pagesOf(file: string, source: string): PageInfo[] {
  const sf = parseSource(file, source);
  return findComponents(sf).map((c) => ({
    name: c.name,
    file,
    kind: 'component',
    root: toTree(c.root, sf),
  }));
}

export function nodeAt(root: JsxNode, path: number[]): JsxNode {
  let n = root;
  for (const i of path) {
    const k = jsxChildren(n);
    if (i < 0 || i >= k.length) throw new RangeError(`No child ${i} at ${path.join('.')}`);
    n = k[i];
  }
  return n;
}

/** Finds any JsxNode in the file at (line, col) 1-based; falls back to the tightest enclosing JsxNode. */
export function findJsxAtLocation(sf: ts.SourceFile, line: number, col: number): JsxNode | undefined {
  let exact: JsxNode | undefined;
  let closest: { node: JsxNode; span: number } | undefined;
  const targetOffset =
    line >= 1 && line <= sf.getLineStarts().length
      ? sf.getPositionOfLineAndCharacter(line - 1, Math.max(0, col - 1))
      : -1;

  const visit = (n: ts.Node): void => {
    if (exact) return;
    if (isJsxNode(n)) {
      const lc = lineColOf(n, sf);
      if (lc.line === line && lc.col === col) {
        exact = n;
        return;
      }
      if (targetOffset >= 0) {
        const start = n.getStart(sf);
        const end = n.getEnd();
        if (targetOffset >= start && targetOffset <= end) {
          const span = end - start;
          if (!closest || span < closest.span) {
            closest = { node: n, span };
          }
        }
      }
    }
    ts.forEachChild(n, visit);
  };
  ts.forEachChild(sf, visit);
  return exact ?? closest?.node;
}

function findPathInRoot(root: JsxNode, target: JsxNode, path: number[] = []): number[] | null {
  if (root === target) return path;
  const kids = jsxChildren(root);
  for (let i = 0; i < kids.length; i++) {
    const hit = findPathInRoot(kids[i], target, [...path, i]);
    if (hit) return hit;
  }
  return null;
}

function collectAncestors(target: JsxNode, sf: ts.SourceFile): { type: string; line: number; col: number }[] {
  const out: { type: string; line: number; col: number }[] = [];
  let cur: ts.Node | undefined = target.parent;
  while (cur) {
    if (isJsxNode(cur)) {
      const lc = lineColOf(cur, sf);
      out.push({ type: tagName(cur, sf), line: lc.line, col: lc.col });
    }
    cur = cur.parent;
  }
  return out;
}

export function inspectAtLocation(
  file: string,
  source: string,
  line: number,
  col: number,
): LocatedNodeInfo | undefined {
  const sf = parseSource(file, source);
  const target = findJsxAtLocation(sf, line, col);
  if (!target) return undefined;

  const comps = findComponents(sf);
  let page: string | null = null;
  let path: number[] | null = null;
  for (const c of comps) {
    const found = findPathInRoot(c.root, target);
    if (found) {
      page = c.name;
      path = found;
      break;
    }
  }

  const node = toTree(target, sf, path ?? []);
  const lines = source.split(/\r?\n/);
  const targetLine = node.line ?? line;
  const startLine = Math.max(1, targetLine - 3);
  const endLine = Math.min(lines.length, targetLine + 5);
  const excerpt = lines.slice(startLine - 1, endLine).join('\n');

  return {
    page,
    path,
    node,
    ancestors: collectAncestors(target, sf),
    sourceExcerpt: excerpt,
    excerptStartLine: startLine,
  };
}
