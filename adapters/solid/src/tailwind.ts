export interface ClassTokenUpdate {
  add?: string[];
  remove?: string[];
  replaceGroups?: Record<string, string>;
}

const DISPLAY_TOKENS = new Set([
  'block',
  'inline-block',
  'inline',
  'flex',
  'inline-flex',
  'grid',
  'inline-grid',
  'hidden',
  'contents',
]);

const FLEX_DIR_TOKENS = new Set(['flex-row', 'flex-row-reverse', 'flex-col', 'flex-col-reverse']);
const JUSTIFY_TOKENS = new Set([
  'justify-start',
  'justify-end',
  'justify-center',
  'justify-between',
  'justify-around',
  'justify-evenly',
  'justify-stretch',
]);
const ITEMS_TOKENS = new Set(['items-start', 'items-end', 'items-center', 'items-baseline', 'items-stretch']);
const TEXT_ALIGN_TOKENS = new Set(['text-left', 'text-center', 'text-right', 'text-justify', 'text-start', 'text-end']);
const FONT_WEIGHT_TOKENS = new Set([
  'font-thin',
  'font-extralight',
  'font-light',
  'font-normal',
  'font-medium',
  'font-semibold',
  'font-bold',
  'font-extrabold',
  'font-black',
]);
const TEXT_SIZE_TOKENS = new Set([
  'text-xs',
  'text-sm',
  'text-base',
  'text-lg',
  'text-xl',
  'text-2xl',
  'text-3xl',
  'text-4xl',
  'text-5xl',
  'text-6xl',
  'text-7xl',
  'text-8xl',
  'text-9xl',
]);

/**
 * Maps a raw utility class (without responsive/state variants like `md:` or `hover:`)
 * to its mutually exclusive conflict group, if any.
 */
export function tailwindGroupOf(token: string): string | undefined {
  if (!token || token.includes(':')) return undefined; // keep responsive/state variants untouched
  if (DISPLAY_TOKENS.has(token)) return 'display';
  if (FLEX_DIR_TOKENS.has(token)) return 'flex-dir';
  if (JUSTIFY_TOKENS.has(token)) return 'justify';
  if (ITEMS_TOKENS.has(token)) return 'items';
  if (TEXT_ALIGN_TOKENS.has(token)) return 'text-align';
  if (FONT_WEIGHT_TOKENS.has(token)) return 'font-weight';
  if (TEXT_SIZE_TOKENS.has(token) || /^text-\[[\d.]/.test(token)) return 'text-size';

  const prefixRules: [RegExp, string][] = [
    [/^gap-x-/, 'gap-x'],
    [/^gap-y-/, 'gap-y'],
    [/^gap-/, 'gap'],
    [/^px-/, 'px'],
    [/^py-/, 'py'],
    [/^pt-/, 'pt'],
    [/^pr-/, 'pr'],
    [/^pb-/, 'pb'],
    [/^pl-/, 'pl'],
    [/^p-/, 'p'],
    [/^mx-/, 'mx'],
    [/^my-/, 'my'],
    [/^mt-/, 'mt'],
    [/^mr-/, 'mr'],
    [/^mb-/, 'mb'],
    [/^ml-/, 'ml'],
    [/^m-/, 'm'],
    [/^rounded(?:$|-)/, 'rounded'],
    [/^w-/, 'w'],
    [/^h-/, 'h'],
    [/^bg-/, 'bg'],
    [/^text-/, 'text-color'],
    [/^border(?:$|-\d|-\[)/, 'border-width'],
    [/^border-/, 'border-color'],
    [/^opacity-/, 'opacity'],
  ];

  for (const [re, group] of prefixRules) {
    if (re.test(token)) return group;
  }
  return undefined;
}

export function splitClassTokens(raw: string): string[] {
  return raw
    .split(/\s+/)
    .map((t) => t.trim())
    .filter(Boolean);
}

/**
 * Merges utility class tokens safely:
 * 1. Removes tokens listed in `remove`.
 * 2. Replaces tokens belonging to any group in `replaceGroups` (or inferred from `add` when desired).
 * 3. Appends new tokens without duplicating existing ones.
 */
export function mergeClassTokens(existing: string, update: ClassTokenUpdate): string {
  const removeSet = new Set((update.remove ?? []).map((t) => t.trim()).filter(Boolean));
  const replaceGroups = new Map<string, string>();

  if (update.replaceGroups) {
    for (const [group, nextToken] of Object.entries(update.replaceGroups)) {
      replaceGroups.set(group, nextToken.trim());
    }
  }

  // Also auto-detect conflict groups for tokens in `add` when they share a known group
  const addTokens: string[] = [];
  for (const raw of update.add ?? []) {
    const t = raw.trim();
    if (!t) continue;
    const g = tailwindGroupOf(t);
    if (g && !replaceGroups.has(g)) {
      replaceGroups.set(g, t);
    } else {
      addTokens.push(t);
    }
  }

  const tokens = splitClassTokens(existing);
  const out: string[] = [];
  const emittedGroups = new Set<string>();

  for (const tok of tokens) {
    if (removeSet.has(tok)) continue;
    const g = tailwindGroupOf(tok);
    if (g && replaceGroups.has(g)) {
      if (!emittedGroups.has(g)) {
        const replacement = replaceGroups.get(g)!;
        if (replacement) out.push(replacement);
        emittedGroups.add(g);
      }
      continue;
    }
    out.push(tok);
  }

  for (const [g, replacement] of replaceGroups.entries()) {
    if (!emittedGroups.has(g) && replacement && !out.includes(replacement)) {
      out.push(replacement);
      emittedGroups.add(g);
    }
  }

  for (const tok of addTokens) {
    if (!out.includes(tok)) {
      out.push(tok);
    }
  }

  return out.join(' ');
}
