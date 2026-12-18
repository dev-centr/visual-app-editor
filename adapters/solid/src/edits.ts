import ts from 'typescript';
import { SourceEditError, type EditOp, type PatchDiff, type SourceLocation } from './model.js';
import {
  attributesOf,
  findComponents,
  findJsxAtLocation,
  isJsxNode,
  jsxChildren,
  nodeAt,
  parseSource,
  type JsxNode,
} from './parse.js';
import { mergeClassTokens } from './tailwind.js';

interface Patch {
  start: number;
  end: number;
  text: string;
}

const applyPatch = (src: string, p: Patch) => src.slice(0, p.start) + p.text + src.slice(p.end);

function indentAt(src: string, pos: number): string {
  const ls = src.lastIndexOf('\n', pos - 1) + 1;
  return /^[ \t]*/.exec(src.slice(ls))![0];
}

/** A prop value as JSX: string literals stay `"x"`, anything else becomes `{expr}`. */
export function jsxValue(v: string): string {
  const t = v.trim();
  if (t.startsWith('{') && t.endsWith('}')) return t;
  if (/^"[^"\\]*"$/.test(t)) return t;
  if (/^'[^'\\]*'$/.test(t)) return `"${t.slice(1, -1)}"`;
  return `{${t}}`;
}

function setAttr(n: JsxNode, sf: ts.SourceFile, name: string, value: string): Patch {
  const attrs = attributesOf(n);
  if (!attrs) throw new SourceEditError('Fragments take no props');
  const ex = attrs.properties.find(
    (a): a is ts.JsxAttribute => ts.isJsxAttribute(a) && a.name.getText(sf) === name,
  );
  const v = jsxValue(value);
  if (ex) return { start: ex.getStart(sf), end: ex.getEnd(), text: `${name}=${v}` };
  const tag = ts.isJsxElement(n) ? n.openingElement.tagName : (n as ts.JsxSelfClosingElement).tagName;
  const at = attrs.properties.length ? attrs.properties[attrs.properties.length - 1].getEnd() : tag.getEnd();
  return { start: at, end: at, text: ` ${name}=${v}` };
}

function removeAttr(n: JsxNode, sf: ts.SourceFile, name: string): Patch {
  const ex = attributesOf(n)?.properties.find(
    (a): a is ts.JsxAttribute => ts.isJsxAttribute(a) && a.name.getText(sf) === name,
  );
  if (!ex) throw new SourceEditError(`No prop ${name}`);
  const start = ex.getFullStart();
  return { start, end: ex.getEnd(), text: '' };
}

function escapeText(v: string): string {
  return /[{}<>]/.test(v) ? `{${JSON.stringify(v)}}` : v;
}

function setText(n: JsxNode, sf: ts.SourceFile, value: string): Patch {
  const v = value.trim().replace(/^(['"])(.*)\1$/s, '$2');
  if (ts.isJsxSelfClosingElement(n)) {
    const name = n.tagName.getText(sf);
    const head = sf.text.slice(n.getStart(sf), n.getEnd()).replace(/\s*\/>$/, '>');
    return { start: n.getStart(sf), end: n.getEnd(), text: `${head}${escapeText(v)}</${name}>` };
  }
  const textual = n.children.filter(
    (c) =>
      (ts.isJsxText(c) && c.getText(sf).trim() !== '') ||
      (ts.isJsxExpression(c) && c.expression && ts.isStringLiteralLike(c.expression)),
  );
  if (textual.length) {
    const first = textual[0];
    const raw = first.getText(sf);
    const lead = ts.isJsxText(first) ? /^\s*/.exec(raw)![0] : '';
    const trail = ts.isJsxText(first) ? /\s*$/.exec(raw)![0] : '';
    return { start: first.getStart(sf), end: first.getEnd(), text: lead + escapeText(v) + trail };
  }
  const at = ts.isJsxElement(n) ? n.openingElement.getEnd() : (n as ts.JsxFragment).openingFragment.getEnd();
  return { start: at, end: at, text: escapeText(v) };
}

function findChildContainer(parent: JsxNode, kid: JsxNode): ts.Node {
  let n: ts.Node = kid;
  while (n.parent && n.parent !== parent) n = n.parent;
  return n;
}

function insertChild(n: JsxNode, sf: ts.SourceFile, snippet: string, index?: number | null): Patch {
  const src = sf.text;
  const kids = jsxChildren(n);
  const snip = snippet.trim();
  if (ts.isJsxSelfClosingElement(n)) {
    const name = n.tagName.getText(sf);
    const ind = indentAt(src, n.getStart(sf));
    const head = src.slice(n.getStart(sf), n.getEnd()).replace(/\s*\/>$/, '>');
    return { start: n.getStart(sf), end: n.getEnd(), text: `${head}\n${ind}  ${snip}\n${ind}</${name}>` };
  }
  const closing = ts.isJsxElement(n) ? n.closingElement : (n as ts.JsxFragment).closingFragment;
  if (index != null && index < kids.length) {
    const before = kids[Math.max(0, index)];
    const ind = indentAt(src, before.getStart(sf));
    return { start: before.getStart(sf), end: before.getStart(sf), text: `${snip}\n${ind}` };
  }
  if (kids.length) {
    const last = kids[kids.length - 1];
    const ind = indentAt(src, last.getStart(sf));
    const anchor = ts.isJsxExpression(last.parent) ? last.parent : findChildContainer(n, last);
    return { start: anchor.getEnd(), end: anchor.getEnd(), text: `\n${ind}${snip}` };
  }
  const ind = indentAt(src, n.getStart(sf));
  const closeStart = closing.getStart(sf);
  const openEnd = ts.isJsxElement(n) ? n.openingElement.getEnd() : (n as ts.JsxFragment).openingFragment.getEnd();
  const between = src.slice(openEnd, closeStart);
  if (between.trim() === '') {
    const st = closeStart - between.length;
    return { start: st, end: closeStart, text: `\n${ind}  ${snip}\n${ind}` };
  }
  return { start: closeStart, end: closeStart, text: `${snip}` };
}

function insertSibling(n: JsxNode, sf: ts.SourceFile, snippet: string, position: 'before' | 'after'): Patch {
  if (!n.parent || (!isJsxNode(n.parent) && !ts.isJsxExpression(n.parent))) {
    throw new SourceEditError('Cannot insert sibling outside a JSX parent');
  }
  const target: ts.Node = n.parent && ts.isJsxExpression(n.parent) ? n.parent : n;
  const src = sf.text;
  const ind = indentAt(src, target.getStart(sf));
  const snip = snippet.trim();
  if (position === 'before') {
    return { start: target.getStart(sf), end: target.getStart(sf), text: `${snip}\n${ind}` };
  }
  return { start: target.getEnd(), end: target.getEnd(), text: `\n${ind}${snip}` };
}

function duplicateNode(n: JsxNode, sf: ts.SourceFile): Patch {
  if (!n.parent || (!isJsxNode(n.parent) && !ts.isJsxExpression(n.parent))) {
    throw new SourceEditError('Cannot duplicate the root element');
  }
  const target: ts.Node = n.parent && ts.isJsxExpression(n.parent) ? n.parent : n;
  const src = sf.text;
  const ind = indentAt(src, target.getStart(sf));
  const clone = src.slice(target.getStart(sf), target.getEnd());
  return { start: target.getEnd(), end: target.getEnd(), text: `\n${ind}${clone}` };
}

function removeNode(n: JsxNode, sf: ts.SourceFile, root?: JsxNode): Patch {
  if (root && n === root) throw new SourceEditError('Cannot remove the component root');
  let target: ts.Node = n;
  if (n.parent && ts.isJsxExpression(n.parent)) target = n.parent;
  else if (!n.parent || !isJsxNode(n.parent)) throw new SourceEditError('Only direct JSX children can be removed');
  const src = sf.text;
  let start = target.getStart(sf);
  const ls = src.lastIndexOf('\n', start - 1);
  if (ls >= 0 && src.slice(ls + 1, start).trim() === '') {
    // Drop leading `\r\n` or `\n` cleanly so CRLF files never lose `\r` on preceding lines
    start = ls > 0 && src[ls - 1] === '\r' ? ls - 1 : ls;
  }
  return { start, end: target.getEnd(), text: '' };
}

function wrapNode(n: JsxNode, sf: ts.SourceFile, wrapper: string, extra: string): Patch {
  const inner = sf.text.slice(n.getStart(sf), n.getEnd());
  const ind = indentAt(sf.text, n.getStart(sf));
  const attrs = extra.trim() ? ' ' + extra.trim() : '';
  const name = wrapper.trim().replace(/^</, '').replace(/\/?>$/, '').split(/\s/)[0];
  const body = inner
    .split(/\r?\n/)
    .map((l, i) => (i === 0 ? l : '  ' + l))
    .join('\n');
  return { start: n.getStart(sf), end: n.getEnd(), text: `<${name}${attrs}>\n${ind}  ${body}\n${ind}</${name}>` };
}

function moveInList(n: JsxNode, sf: ts.SourceFile, delta: number): Patch {
  if (!n.parent || !isJsxNode(n.parent)) {
    throw new SourceEditError('Cannot move the root or non-direct child');
  }
  const parent = n.parent;
  const kids = jsxChildren(parent);
  const i = kids.indexOf(n);
  if (i < 0) throw new SourceEditError('Node is not a direct child list item');
  const j = i + delta;
  if (j < 0 || j >= kids.length) throw new SourceEditError('Already at the edge');
  const a = findChildContainer(parent, kids[Math.min(i, j)]);
  const b = findChildContainer(parent, kids[Math.max(i, j)]);
  const src = sf.text;
  const as = a.getStart(sf),
    ae = a.getEnd(),
    bs = b.getStart(sf),
    be = b.getEnd();
  return { start: as, end: be, text: src.slice(bs, be) + src.slice(ae, bs) + src.slice(as, ae) };
}

function updateClassTokens(
  n: JsxNode,
  sf: ts.SourceFile,
  op: Extract<EditOp, { op: 'updateClassTokens' }>,
): Patch {
  const attrs = attributesOf(n);
  if (!attrs) throw new SourceEditError('Fragments take no class attributes');

  const classAttr = attrs.properties.find(
    (a): a is ts.JsxAttribute =>
      ts.isJsxAttribute(a) && (a.name.getText(sf) === 'class' || a.name.getText(sf) === 'className'),
  );
  const attrName = classAttr ? classAttr.name.getText(sf) : (op.attrName ?? 'class');

  if (!classAttr) {
    const merged = mergeClassTokens('', { add: op.add, remove: op.remove, replaceGroups: op.replaceGroups });
    if (!merged) return { start: n.getStart(sf), end: n.getStart(sf), text: '' };
    const tag = ts.isJsxElement(n) ? n.openingElement.tagName : (n as ts.JsxSelfClosingElement).tagName;
    const at = attrs.properties.length ? attrs.properties[attrs.properties.length - 1].getEnd() : tag.getEnd();
    return { start: at, end: at, text: ` ${attrName}=${JSON.stringify(merged)}` };
  }

  const init = classAttr.initializer;
  if (!init) {
    const merged = mergeClassTokens('', { add: op.add, remove: op.remove, replaceGroups: op.replaceGroups });
    return {
      start: classAttr.getStart(sf),
      end: classAttr.getEnd(),
      text: merged ? `${attrName}=${JSON.stringify(merged)}` : '',
    };
  }

  if (ts.isStringLiteral(init)) {
    const merged = mergeClassTokens(init.text, {
      add: op.add,
      remove: op.remove,
      replaceGroups: op.replaceGroups,
    });
    if (!merged) {
      return { start: classAttr.getFullStart(), end: classAttr.getEnd(), text: '' };
    }
    return { start: init.getStart(sf), end: init.getEnd(), text: JSON.stringify(merged) };
  }

  if (ts.isJsxExpression(init) && init.expression) {
    const expr = init.expression;
    if (ts.isStringLiteral(expr) || ts.isNoSubstitutionTemplateLiteral(expr)) {
      const merged = mergeClassTokens(expr.text, {
        add: op.add,
        remove: op.remove,
        replaceGroups: op.replaceGroups,
      });
      if (!merged) return { start: classAttr.getFullStart(), end: classAttr.getEnd(), text: '' };
      return { start: expr.getStart(sf), end: expr.getEnd(), text: JSON.stringify(merged) };
    }
    // Solid 2.0 array class syntax: class={['base card', { active: isActive() }]}
    if (ts.isArrayLiteralExpression(expr)) {
      const firstStr = expr.elements.find(
        (el): el is ts.StringLiteral | ts.NoSubstitutionTemplateLiteral =>
          ts.isStringLiteral(el) || ts.isNoSubstitutionTemplateLiteral(el),
      );
      if (firstStr) {
        const merged = mergeClassTokens(firstStr.text, {
          add: op.add,
          remove: op.remove,
          replaceGroups: op.replaceGroups,
        });
        return { start: firstStr.getStart(sf), end: firstStr.getEnd(), text: JSON.stringify(merged) };
      }
      const merged = mergeClassTokens('', {
        add: op.add,
        remove: op.remove,
        replaceGroups: op.replaceGroups,
      });
      if (!merged) return { start: n.getStart(sf), end: n.getStart(sf), text: '' };
      if (expr.elements.length > 0) {
        const first = expr.elements[0];
        return { start: first.getStart(sf), end: first.getStart(sf), text: `${JSON.stringify(merged)}, ` };
      }
      return {
        start: expr.getStart(sf) + 1,
        end: expr.getEnd() - 1,
        text: JSON.stringify(merged),
      };
    }
  }

  throw new SourceEditError(`Cannot safely merge static classes into dynamic ${attrName} expression`);
}

function toCamelCase(k: string): string {
  return k.replace(/-([a-z])/g, (_, ch: string) => ch.toUpperCase());
}

function toKebabCase(k: string): string {
  return k.replace(/([a-z0-9])([A-Z])/g, '$1-$2').toLowerCase();
}

function parseCssString(raw: string): Map<string, string> {
  const map = new Map<string, string>();
  for (const part of raw.split(';')) {
    const idx = part.indexOf(':');
    if (idx < 0) continue;
    const key = part.slice(0, idx).trim().toLowerCase();
    const val = part.slice(idx + 1).trim();
    if (key && val) map.set(key, val);
  }
  return map;
}

function serializeCssString(map: Map<string, string>): string {
  return [...map.entries()].map(([k, v]) => `${k}: ${v}`).join('; ');
}

function stylePropKeyName(prop: ts.ObjectLiteralElementLike, sf: ts.SourceFile): string | undefined {
  if (!ts.isPropertyAssignment(prop) && !ts.isShorthandPropertyAssignment(prop)) return undefined;
  const name = prop.name;
  if (ts.isIdentifier(name)) return name.text;
  if (ts.isStringLiteral(name) || ts.isNumericLiteral(name)) return name.text;
  return name.getText(sf);
}

function formatStyleObjectKey(key: string): string {
  return /^[a-zA-Z_$][a-zA-Z0-9_$]*$/.test(key) ? key : JSON.stringify(key);
}

function formatStyleObjectValue(val: string): string {
  const t = val.trim();
  if ((t.startsWith("'") && t.endsWith("'")) || (t.startsWith('"') && t.endsWith('"'))) {
    return t;
  }
  return JSON.stringify(t);
}

function updateStyleProps(
  n: JsxNode,
  sf: ts.SourceFile,
  op: Extract<EditOp, { op: 'updateStyleProps' }>,
): Patch {
  const attrs = attributesOf(n);
  if (!attrs) throw new SourceEditError('Fragments take no style attribute');
  const styleAttr = attrs.properties.find(
    (a): a is ts.JsxAttribute => ts.isJsxAttribute(a) && a.name.getText(sf) === 'style',
  );
  const setEntries = Object.entries(op.set ?? {});
  const removeKeys = new Set((op.remove ?? []).map((k) => k.trim()).filter(Boolean));

  if (!styleAttr) {
    if (setEntries.length === 0) return { start: n.getStart(sf), end: n.getStart(sf), text: '' };
    const tag = ts.isJsxElement(n) ? n.openingElement.tagName : (n as ts.JsxSelfClosingElement).tagName;
    const at = attrs.properties.length ? attrs.properties[attrs.properties.length - 1].getEnd() : tag.getEnd();
    if (op.format === 'string') {
      const css = setEntries.map(([k, v]) => `${toKebabCase(k)}: ${v}`).join('; ');
      return { start: at, end: at, text: ` style=${JSON.stringify(css)}` };
    }
    const entries = setEntries.map(([k, v]) => `${formatStyleObjectKey(k)}: ${formatStyleObjectValue(v)}`).join(', ');
    return { start: at, end: at, text: ` style={{ ${entries} }}` };
  }

  const init = styleAttr.initializer;
  if (init && ts.isStringLiteral(init)) {
    const map = parseCssString(init.text);
    for (const rk of removeKeys) {
      map.delete(rk.toLowerCase());
      map.delete(toKebabCase(rk));
    }
    for (const [k, v] of setEntries) {
      const keb = toKebabCase(k);
      if (v.trim() === '') map.delete(keb);
      else map.set(keb, v.trim());
    }
    if (map.size === 0) return { start: styleAttr.getFullStart(), end: styleAttr.getEnd(), text: '' };
    return { start: init.getStart(sf), end: init.getEnd(), text: JSON.stringify(serializeCssString(map)) };
  }

  if (init && ts.isJsxExpression(init) && init.expression) {
    const expr = init.expression;
    if (ts.isStringLiteral(expr) || ts.isNoSubstitutionTemplateLiteral(expr)) {
      const map = parseCssString(expr.text);
      for (const rk of removeKeys) {
        map.delete(rk.toLowerCase());
        map.delete(toKebabCase(rk));
      }
      for (const [k, v] of setEntries) {
        const keb = toKebabCase(k);
        if (v.trim() === '') map.delete(keb);
        else map.set(keb, v.trim());
      }
      if (map.size === 0) return { start: styleAttr.getFullStart(), end: styleAttr.getEnd(), text: '' };
      return { start: expr.getStart(sf), end: expr.getEnd(), text: JSON.stringify(serializeCssString(map)) };
    }

    if (ts.isObjectLiteralExpression(expr)) {
      const pairs: string[] = [];
      const handledKeys = new Set<string>();
      const setMap = new Map<string, string>();
      for (const [k, v] of setEntries) {
        setMap.set(k, v);
      }

      const matchesKey = (propKey: string, query: string) =>
        propKey === query || toCamelCase(propKey) === toCamelCase(query) || toKebabCase(propKey) === toKebabCase(query);

      for (const prop of expr.properties) {
        if (ts.isSpreadAssignment(prop)) {
          pairs.push(prop.getText(sf));
          continue;
        }
        const pk = stylePropKeyName(prop, sf);
        if (!pk) {
          pairs.push(prop.getText(sf));
          continue;
        }
        let shouldRemove = false;
        for (const rk of removeKeys) {
          if (matchesKey(pk, rk)) {
            shouldRemove = true;
            break;
          }
        }
        if (shouldRemove) continue;

        let replaced: string | undefined;
        for (const [sk, sv] of setMap.entries()) {
          if (matchesKey(pk, sk)) {
            handledKeys.add(sk);
            if (sv.trim() === '') {
              shouldRemove = true;
            } else {
              replaced = `${formatStyleObjectKey(pk)}: ${formatStyleObjectValue(sv)}`;
            }
            break;
          }
        }
        if (shouldRemove) continue;
        pairs.push(replaced ?? prop.getText(sf));
      }

      for (const [sk, sv] of setMap.entries()) {
        if (!handledKeys.has(sk) && sv.trim() !== '') {
          pairs.push(`${formatStyleObjectKey(sk)}: ${formatStyleObjectValue(sv)}`);
        }
      }

      if (pairs.length === 0) {
        return { start: styleAttr.getFullStart(), end: styleAttr.getEnd(), text: '' };
      }
      return { start: expr.getStart(sf), end: expr.getEnd(), text: `{ ${pairs.join(', ')} }` };
    }
  }

  throw new SourceEditError('Cannot edit dynamic style expression directly');
}

function executeNodeOp(n: JsxNode, sf: ts.SourceFile, op: Exclude<EditOp, { op: 'replaceSource' }>, root?: JsxNode): Patch {
  switch (op.op) {
    case 'setArgument':
      return setAttr(n, sf, op.name, op.value);
    case 'removeArgument':
      return removeAttr(n, sf, op.name);
    case 'setPositional':
      if (op.index !== 0) throw new SourceEditError('JSX has a single positional slot (text)');
      return setText(n, sf, op.value);
    case 'setText':
      return setText(n, sf, op.value);
    case 'insertChild':
      return insertChild(n, sf, op.snippet, op.index);
    case 'insertSibling':
      return insertSibling(n, sf, op.snippet, op.position);
    case 'duplicateNode':
      return duplicateNode(n, sf);
    case 'removeNode':
      return removeNode(n, sf, root);
    case 'wrapNode':
      return wrapNode(n, sf, op.wrapper, op.extraArgs ?? '');
    case 'moveInList':
      return moveInList(n, sf, op.delta);
    case 'updateClassTokens':
      return updateClassTokens(n, sf, op);
    case 'updateStyleProps':
      return updateStyleProps(n, sf, op);
  }
}

function finalizePatchedSource(file: string, original: string, patch: Patch): string {
  const normalizedPatch = original.includes('\r\n')
    ? { ...patch, text: patch.text.replace(/\r?\n/g, '\r\n') }
    : patch;
  const out = applyPatch(original, normalizedPatch);
  const check = parseSource(file, out) as ts.SourceFile & { parseDiagnostics?: ts.Diagnostic[] };
  if (check.parseDiagnostics?.length) {
    throw new SourceEditError(
      `Edit would break ${file}: ${ts.flattenDiagnosticMessageText(check.parseDiagnostics[0].messageText, '\n')}`,
    );
  }
  return out;
}

/** Apply one edit to `source` for component `page` (path-based protocol) and return the new source. */
export function applyEdit(file: string, source: string, page: string, op: EditOp): string {
  if (op.op === 'replaceSource') {
    const check = parseSource(file, op.text) as ts.SourceFile & { parseDiagnostics?: ts.Diagnostic[] };
    if (check.parseDiagnostics?.length) {
      throw new SourceEditError(
        `Edit would break ${file}: ${ts.flattenDiagnosticMessageText(check.parseDiagnostics[0].messageText, '\n')}`,
      );
    }
    return op.text;
  }
  const sf = parseSource(file, source);
  const comp = findComponents(sf).find((c) => c.name === page);
  if (!comp) throw new SourceEditError(`No component ${page} in ${file}`);
  let n: JsxNode;
  try {
    n = nodeAt(comp.root, op.path);
  } catch (e) {
    throw new SourceEditError((e as Error).message);
  }
  const p = executeNodeOp(n, sf, op, comp.root);
  return finalizePatchedSource(file, source, p);
}

/** Apply one edit directly at a 1-based `(line, col)` location anywhere in `file`. */
export function applyEditAtLocation(
  file: string,
  source: string,
  loc: Pick<SourceLocation, 'line' | 'col'>,
  op: EditOp,
): string {
  if (op.op === 'replaceSource') {
    return applyEdit(file, source, '', op);
  }
  const sf = parseSource(file, source);
  const n = findJsxAtLocation(sf, loc.line, loc.col);
  if (!n) throw new SourceEditError(`No JSX element at ${file}:${loc.line}:${loc.col}`);
  const p = executeNodeOp(n, sf, op);
  return finalizePatchedSource(file, source, p);
}

/** Produces a concise line-range diff summary between `before` and `after`. */
export function computeDiffSummary(before: string, after: string): PatchDiff {
  const a = before.split(/\r?\n/);
  const b = after.split(/\r?\n/);
  let prefix = 0;
  while (prefix < a.length && prefix < b.length && a[prefix] === b[prefix]) {
    prefix++;
  }
  let suffix = 0;
  while (
    suffix < a.length - prefix &&
    suffix < b.length - prefix &&
    a[a.length - 1 - suffix] === b[b.length - 1 - suffix]
  ) {
    suffix++;
  }
  const aEnd = a.length - suffix;
  const bEnd = b.length - suffix;
  return {
    startLine: prefix + 1,
    endLine: Math.max(prefix + 1, aEnd),
    before: a.slice(prefix, aEnd).join('\n'),
    after: b.slice(prefix, bEnd).join('\n'),
  };
}
