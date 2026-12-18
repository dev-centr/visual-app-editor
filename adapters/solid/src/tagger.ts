import MagicString from 'magic-string';
import ts from 'typescript';

export interface TaggerOptions {
  file: string;
  attrName?: string;
  skipTags?: Set<string>;
}

export interface TaggerResult {
  code: string;
  map: ReturnType<MagicString['generateMap']> | null;
  taggedCount: number;
}

const DEFAULT_SKIP_TAGS = new Set([
  'html',
  'head',
  'title',
  'meta',
  'link',
  'script',
  'style',
  'base',
  'noscript',
  'template',
  'slot',
  'defs',
  'lineargradient',
  'radialgradient',
  'stop',
  'clippath',
  'mask',
  'filter',
  'fegaussianblur',
  'fecolormatrix',
  'feoffset',
  'feblend',
  'femerge',
  'femergenode',
]);

function hasAttribute(attrs: ts.JsxAttributes, attrName: string, sf: ts.SourceFile): boolean {
  for (const prop of attrs.properties) {
    if (ts.isJsxAttribute(prop) && prop.name.getText(sf) === attrName) {
      return true;
    }
  }
  return false;
}

function normalizeSourcePath(file: string): string {
  return file.replace(/\\/g, '/').replace(/^\/+/, '');
}

/**
 * Injects deterministic `data-vae-source="file:line:col"` onto intrinsic HTML/SVG
 * JSX elements in dev mode. Leaves line numbers completely untouched (single-line
 * insertion right after the tag name) so source maps, diagnostics, and SSR hydration stay exact.
 */
export function injectSourceLocations(code: string, options: TaggerOptions): TaggerResult {
  const attrName = options.attrName ?? 'data-vae-source';
  const skipTags = options.skipTags ?? DEFAULT_SKIP_TAGS;
  const cleanFile = normalizeSourcePath(options.file);
  const kind = /\.tsx$/i.test(cleanFile) ? ts.ScriptKind.TSX : ts.ScriptKind.JSX;
  const sf = ts.createSourceFile(cleanFile, code, ts.ScriptTarget.Latest, true, kind);
  const ms = new MagicString(code);
  let taggedCount = 0;

  const visit = (node: ts.Node): void => {
    if (ts.isJsxOpeningElement(node) || ts.isJsxSelfClosingElement(node)) {
      const tag = node.tagName.getText(sf);
      // Tag intrinsic DOM / custom-element tags (`^[a-z]`); skip PascalCase components and skipped tags
      if (/^[a-z][a-z0-9-]*$/.test(tag) && !skipTags.has(tag.toLowerCase())) {
        if (!hasAttribute(node.attributes, attrName, sf)) {
          const elementStart = ts.isJsxOpeningElement(node) ? node.parent.getStart(sf) : node.getStart(sf);
          const lc = sf.getLineAndCharacterOfPosition(elementStart);
          const value = `${cleanFile}:${lc.line + 1}:${lc.character + 1}`;
          ms.appendLeft(node.tagName.getEnd(), ` ${attrName}="${value}"`);
          taggedCount++;
        }
      }
    }
    ts.forEachChild(node, visit);
  };

  ts.forEachChild(sf, visit);

  if (taggedCount === 0) {
    return { code, map: null, taggedCount: 0 };
  }

  return {
    code: ms.toString(),
    map: ms.generateMap({
      source: cleanFile,
      includeContent: true,
      hires: true,
    }),
    taggedCount,
  };
}
