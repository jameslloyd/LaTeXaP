import type {
  EditorFindMatch,
  EditorFindOptions,
  EditorReplacementItem,
} from "../types";

export interface FindMatchesResult {
  matches: EditorFindMatch[];
  error: string | null;
}

function escapeRegExp(literal: string): string {
  return literal.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function buildSearchRegExp(
  query: string,
  options: EditorFindOptions
): { regex: RegExp | null; error: string | null } {
  const basePattern = options.useRegex ? query : escapeRegExp(query);

  let pattern = basePattern;
  if (options.wholeWord) {
    const leadingBoundary = query.startsWith("\\")
      ? "(?<![\\\\A-Za-z0-9_@])"
      : "(?<![A-Za-z0-9_@])";
    const trailingBoundary = "(?![A-Za-z0-9_@*])";
    pattern = `${leadingBoundary}(?:${basePattern})${trailingBoundary}`;
  }

  const flags = options.caseSensitive ? "gm" : "gim";
  try {
    return { regex: new RegExp(pattern, flags), error: null };
  } catch (err) {
    return {
      regex: null,
      error:
        err instanceof Error
          ? `Invalid regular expression: ${err.message}`
          : "Invalid regular expression",
    };
  }
}

function computeLineStarts(source: string): number[] {
  const starts = [0];
  for (let i = 0; i < source.length; i += 1) {
    if (source.charCodeAt(i) === 10) {
      starts.push(i + 1);
    }
  }
  return starts;
}

function lineForOffset(offset: number, lineStarts: number[]): number {
  let low = 0;
  let high = lineStarts.length - 1;
  while (low <= high) {
    const mid = (low + high) >> 1;
    if (lineStarts[mid] <= offset) {
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return Math.max(1, high + 1);
}

export function findMatchesInText(
  source: string,
  query: string,
  options: EditorFindOptions,
  maxMatches = 5000
): FindMatchesResult {
  if (!source || !query) {
    return { matches: [], error: null };
  }

  const { regex, error } = buildSearchRegExp(query, options);
  if (!regex || error) {
    return { matches: [], error };
  }

  const lineStarts = computeLineStarts(source);
  const matches: EditorFindMatch[] = [];
  let execResult: RegExpExecArray | null;

  while (
    matches.length < maxMatches &&
    (execResult = regex.exec(source)) !== null
  ) {
    const matchedText = execResult[0];
    const from = execResult.index;
    if (matchedText.length === 0) {
      regex.lastIndex = from + 1;
      if (regex.lastIndex > source.length) break;
      continue;
    }
    const to = from + matchedText.length;
    matches.push({
      index: matches.length,
      line: lineForOffset(from, lineStarts),
      from,
      to,
      matchedText,
    });
  }

  return { matches, error: null };
}

export function resolveReplacementString(
  match: EditorFindMatch,
  query: string,
  replacement: string,
  options: EditorFindOptions
): string {
  if (!options.useRegex) {
    return replacement;
  }
  const singleFlags = options.caseSensitive ? "m" : "im";
  try {
    const singleRegex = new RegExp(query, singleFlags);
    return match.matchedText.replace(singleRegex, replacement);
  } catch {
    return replacement;
  }
}

export function buildReplaceAllItems(
  source: string,
  query: string,
  replacement: string,
  options: EditorFindOptions
): { items: EditorReplacementItem[]; error: string | null } {
  const { matches, error } = findMatchesInText(source, query, options);
  if (error) {
    return { items: [], error };
  }
  const items: EditorReplacementItem[] = matches.map((m) => ({
    from: m.from,
    to: m.to,
    insert: resolveReplacementString(m, query, replacement, options),
  }));
  return { items, error: null };
}

export function nearestMatchIndex(
  cursorOffset: number,
  matches: EditorFindMatch[]
): number | null {
  if (matches.length === 0) return null;
  const idx = matches.findIndex((m) => m.from >= cursorOffset);
  return idx >= 0 ? idx : 0;
}
