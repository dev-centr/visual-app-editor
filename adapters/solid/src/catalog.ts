import fs from 'node:fs';
import path from 'node:path';
import ts from 'typescript';
import type { ToolkitManifest, WidgetParam, WidgetSpec } from './model.js';
import { findComponents, parseSource } from './parse.js';

const p = (name: string, type = 'string', required = false): WidgetParam => ({
  name,
  type,
  named: true,
  required,
});

/** Intrinsic DOM elements tailored for SolidJS (`class`, `for`, `onClick`, `onInput`). */
const SOLID_DOM: [string, string, WidgetParam[]][] = [
  ['div', 'Layout', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['section', 'Layout', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['header', 'Layout', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['footer', 'Layout', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['main', 'Layout', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['nav', 'Layout', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['article', 'Layout', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['aside', 'Layout', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['h1', 'Text', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['h2', 'Text', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['h3', 'Text', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['p', 'Text', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['span', 'Text', [p('class'), p('style', 'JSX.CSSProperties | string')]],
  ['a', 'Text', [p('href'), p('target'), p('class')]],
  ['img', 'Display', [p('src', 'string', true), p('alt', 'string', true), p('width', 'number'), p('height', 'number'), p('class')]],
  ['ul', 'Lists', [p('class')]],
  ['li', 'Lists', [p('class')]],
  ['button', 'Inputs', [p('type'), p('class'), p('onClick', '() => void'), p('disabled', 'boolean')]],
  ['input', 'Inputs', [p('type'), p('value'), p('placeholder'), p('class'), p('onInput', '(e: InputEvent) => void')]],
  ['textarea', 'Inputs', [p('value'), p('placeholder'), p('class'), p('onInput', '(e: InputEvent) => void')]],
  ['label', 'Inputs', [p('for'), p('class')]],
  ['form', 'Inputs', [p('class'), p('onSubmit', '(e: SubmitEvent) => void')]],
];

const SOLID_DOM_SNIPPETS: Record<string, string> = {
  div: '<div class="p-4">Container</div>',
  section: '<section class="p-6">\n  <h2>Section</h2>\n</section>',
  h1: '<h1>Heading</h1>',
  h2: '<h2>Subheading</h2>',
  p: '<p>Paragraph text</p>',
  span: '<span>Inline text</span>',
  a: '<a href="#">Link</a>',
  button: '<button type="button">Action</button>',
  img: '<img src="" alt="" />',
  input: '<input type="text" placeholder="Type here" />',
  ul: '<ul>\n  <li>Item</li>\n</ul>',
};

/** SolidJS 2.0 & 1.x built-in control flow & boundary primitives. */
const SOLID_FLOW: [string, string, WidgetParam[]][] = [
  ['Show', 'Control Flow', [p('when', 'unknown', true), p('fallback', 'JSX.Element')]],
  ['For', 'Control Flow', [p('each', 'readonly T[]', true), p('keyed', 'boolean')]],
  ['Switch', 'Control Flow', [p('fallback', 'JSX.Element')]],
  ['Match', 'Control Flow', [p('when', 'unknown', true)]],
  ['Portal', 'Control Flow', [p('mount', 'Node')]],
  ['Dynamic', 'Control Flow', [p('component', 'Component<any>', true)]],
  ['Loading', 'Async & Error', [p('fallback', 'JSX.Element')]],
  ['Errored', 'Async & Error', [p('fallback', '(err: unknown, reset: () => void) => JSX.Element')]],
];

const SOLID_FLOW_SNIPPETS: Record<string, string> = {
  Show: '<Show when={true}>\n  <div>Visible</div>\n</Show>',
  For: '<For each={[]}>\n  {(item) => <div>{String(item)}</div>}\n</For>',
  Switch: '<Switch>\n  <Match when={true}><div>Matched</div></Match>\n</Switch>',
  Match: '<Match when={true}><div>Matched</div></Match>',
  Portal: '<Portal>\n  <div>Portal content</div>\n</Portal>',
  Dynamic: '<Dynamic component={"div"} />',
  Loading: '<Loading fallback={<div>Loading...</div>}>\n  <div>Ready</div>\n</Loading>',
  Errored: '<Errored fallback={(err) => <div>{String(err())}</div>}>\n  <div>Content</div>\n</Errored>',
};

const SOLID_ROUTER: [string, string, WidgetParam[]][] = [
  ['A', 'Navigation', [p('href', 'string', true), p('class'), p('activeClass'), p('end', 'boolean')]],
  ['Navigate', 'Navigation', [p('href', 'string', true)]],
  ['Route', 'Navigation', [p('path', 'string', true), p('component', 'Component<any>')]],
];

const SOLID_ROUTER_SNIPPETS: Record<string, string> = {
  A: '<A href="/">Link</A>',
  Navigate: '<Navigate href="/" />',
  Route: '<Route path="/" component={Home} />',
};

function fixed(id: string, rows: [string, string, WidgetParam[]][], snippets: Record<string, string>): WidgetSpec[] {
  return rows.map(([c, category, params]) => ({
    class: c,
    toolkit: id,
    params,
    category,
    snippet: snippets[c],
  }));
}

function typesEntry(pkgDir: string): string | undefined {
  try {
    const pj = JSON.parse(fs.readFileSync(path.join(pkgDir, 'package.json'), 'utf8'));
    for (const k of [pj.types, pj.typings, 'dist/index.d.ts', 'types/index.d.ts', 'index.d.ts']) {
      if (k && fs.existsSync(path.join(pkgDir, k))) return path.join(pkgDir, k);
    }
    if (pj.exports?.['.']) {
      const exp = pj.exports['.'];
      const t = typeof exp === 'string' ? undefined : exp.types ?? exp.import?.types ?? exp.default?.types;
      if (typeof t === 'string' && fs.existsSync(path.join(pkgDir, t))) return path.join(pkgDir, t);
    }
  } catch {
    /* package missing */
  }
  return undefined;
}

/**
 * Introspects any installed Solid / JSX component package via TypeScript's type checker
 * on its `.d.ts` declarations, extracting exported PascalCase components and their props.
 */
export function introspectPackage(
  projectRoot: string,
  manifest: ToolkitManifest,
  limitProps = 40,
): WidgetSpec[] | undefined {
  const pkgDir = path.join(projectRoot, 'node_modules', manifest.package);
  const entry = typesEntry(pkgDir);
  if (!entry) return undefined;

  const program = ts.createProgram([entry], {
    jsx: ts.JsxEmit.Preserve,
    moduleResolution: ts.ModuleResolutionKind.NodeNext,
    module: ts.ModuleKind.NodeNext,
    skipLibCheck: true,
    noEmit: true,
    types: [],
  });
  const checker = program.getTypeChecker();
  const sf = program.getSourceFile(entry);
  const mod = sf && checker.getSymbolAtLocation(sf);
  if (!mod) return undefined;

  const out: WidgetSpec[] = [];
  for (const ex of checker.getExportsOfModule(mod)) {
    if (!/^[A-Z]/.test(ex.name)) continue;
    const sym = ex.flags & ts.SymbolFlags.Alias ? checker.getAliasedSymbol(ex) : ex;
    if (!(sym.flags & ts.SymbolFlags.Value)) continue;
    const decl = sym.valueDeclaration ?? sym.declarations?.[0];
    if (!decl) continue;

    const t = checker.getTypeOfSymbolAtLocation(sym, decl);
    const sig = t.getCallSignatures()[0] ?? t.getConstructSignatures()[0];
    if (!sig) continue;

    const params: WidgetParam[] = [];
    if (sig.parameters.length > 0) {
      const propsSym = sig.parameters[0];
      const propsType = checker.getTypeOfSymbolAtLocation(propsSym, decl);
      const props = propsType.getProperties();
      if (!props.length && !(propsType.flags & ts.TypeFlags.Object)) continue;
      for (const pr of props.slice(0, limitProps)) {
        if (pr.name === 'children' || pr.name === 'key' || pr.name === 'ref') continue;
        const pd = pr.valueDeclaration ?? pr.declarations?.[0];
        const pt = pd ? checker.typeToString(checker.getTypeOfSymbolAtLocation(pr, pd)) : 'unknown';
        params.push({
          name: pr.name,
          type: pt,
          named: true,
          required: !(pr.flags & ts.SymbolFlags.Optional),
        });
      }
    }

    out.push({
      class: ex.name,
      toolkit: manifest.id,
      params,
      category: 'Components',
      doc: ts.displayPartsToString(sym.getDocumentationComment(checker)) || undefined,
    });
  }
  return out.sort((a, b) => a.class.localeCompare(b.class));
}

function defaultSnippetForComponent(name: string, params: WidgetParam[]): string {
  const reqArgs = params
    .filter((pr) => pr.required)
    .map((pr) => {
      if (pr.type === 'string') return `${pr.name}="${pr.name}"`;
      if (pr.type === 'number') return `${pr.name}={0}`;
      if (pr.type === 'boolean') return `${pr.name}={false}`;
      return `${pr.name}={undefined}`;
    });
  return reqArgs.length ? `<${name} ${reqArgs.join(' ')} />` : `<${name} />`;
}

/**
 * Scans the user's own `src/components` and `src/ui` directories for `.tsx`/`.jsx`
 * components so custom project components appear directly in the visual Palette.
 */
export function scanProjectComponents(projectRoot: string): WidgetSpec[] {
  const specs: WidgetSpec[] = [];
  const seen = new Set<string>();
  const scanDirs = ['src/components', 'src/ui', 'app/components'];

  const files: string[] = [];
  const walk = (dir: string) => {
    if (!fs.existsSync(dir)) return;
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (entry.name.startsWith('.') || entry.name === 'node_modules') continue;
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (/\.(tsx|jsx)$/i.test(entry.name)) files.push(full);
    }
  };
  for (const rel of scanDirs) walk(path.join(projectRoot, rel));

  if (files.length === 0) return specs;

  for (const absFile of files) {
    const source = fs.readFileSync(absFile, 'utf8');
    const sf = parseSource(absFile, source);
    const comps = findComponents(sf);
    for (const c of comps) {
      if (c.name === 'Default' || seen.has(c.name)) continue;
      seen.add(c.name);
      const params: WidgetParam[] = extractPropsFromSourceFile(sf, c.name);
      specs.push({
        class: c.name,
        toolkit: 'project',
        category: 'Project',
        params,
        snippet: defaultSnippetForComponent(c.name, params),
        doc: `Defined in ${path.relative(projectRoot, absFile).replace(/\\/g, '/')}`,
      });
    }
  }

  return specs.sort((a, b) => a.class.localeCompare(b.class));
}

function extractPropsFromSourceFile(sf: ts.SourceFile, compName: string): WidgetParam[] {
  const params: WidgetParam[] = [];
  const pushInterfaceMembers = (members: ts.NodeArray<ts.TypeElement>) => {
    for (const m of members) {
      if (ts.isPropertySignature(m) && m.name) {
        const name = m.name.getText(sf);
        if (name === 'children' || name === 'ref') continue;
        params.push({
          name,
          type: m.type ? m.type.getText(sf) : 'unknown',
          named: true,
          required: !m.questionToken,
        });
      }
    }
  };

  let paramTypeNode: ts.TypeNode | undefined;
  for (const st of sf.statements) {
    if (ts.isFunctionDeclaration(st) && st.name?.text === compName && st.parameters[0]?.type) {
      paramTypeNode = st.parameters[0].type;
    } else if (ts.isVariableStatement(st)) {
      for (const d of st.declarationList.declarations) {
        if (ts.isIdentifier(d.name) && d.name.text === compName) {
          if (d.type && ts.isTypeReferenceNode(d.type) && d.type.typeArguments?.[0]) {
            paramTypeNode = d.type.typeArguments[0];
          } else if (d.initializer && (ts.isArrowFunction(d.initializer) || ts.isFunctionExpression(d.initializer))) {
            paramTypeNode = d.initializer.parameters[0]?.type;
          }
        }
      }
    }
  }

  if (!paramTypeNode) return params;
  if (ts.isTypeLiteralNode(paramTypeNode)) {
    pushInterfaceMembers(paramTypeNode.members);
    return params;
  }
  if (ts.isTypeReferenceNode(paramTypeNode) && ts.isIdentifier(paramTypeNode.typeName)) {
    const typeName = paramTypeNode.typeName.text;
    for (const st of sf.statements) {
      if (ts.isInterfaceDeclaration(st) && st.name.text === typeName) {
        pushInterfaceMembers(st.members);
        return params;
      }
      if (ts.isTypeAliasDeclaration(st) && st.name.text === typeName && ts.isTypeLiteralNode(st.type)) {
        pushInterfaceMembers(st.type.members);
        return params;
      }
    }
  }
  return params;
}

export function loadToolkit(
  manifest: ToolkitManifest,
  projectRoot?: string,
): { widgets: WidgetSpec[]; source: string } {
  if (manifest.id === 'solid-dom' || manifest.package === 'solid-dom') {
    return { widgets: fixed(manifest.id, SOLID_DOM, SOLID_DOM_SNIPPETS), source: 'builtin' };
  }
  if (manifest.id === 'solid-flow' || manifest.package === 'solid-js') {
    return { widgets: fixed(manifest.id, SOLID_FLOW, SOLID_FLOW_SNIPPETS), source: 'builtin' };
  }
  if (manifest.id === 'solid-router' || manifest.package === '@solidjs/router') {
    return { widgets: fixed(manifest.id, SOLID_ROUTER, SOLID_ROUTER_SNIPPETS), source: 'builtin' };
  }
  if (manifest.id === 'project' && projectRoot) {
    return { widgets: scanProjectComponents(projectRoot), source: 'project' };
  }
  if (projectRoot) {
    const w = introspectPackage(projectRoot, manifest);
    if (w && w.length) return { widgets: w, source: 'introspected' };
  }
  return { widgets: [], source: 'missing' };
}
