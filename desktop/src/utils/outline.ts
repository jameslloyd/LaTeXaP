import type { OutlineItem } from "../types";

const SECTION_RE = /\\(section|subsection|subsubsection)\*?\{([^}]+)\}/;
const MACRO_RE = /\\(?:NewDocumentCommand|RenewDocumentCommand|DeclareDocumentCommand|cs_new(?::[a-zA-Z]+)?)\s*\{?(\\[A-Za-z_:@]+)\}?/;

export function parseDocumentOutline(source: string): OutlineItem[] {
  const items: OutlineItem[] = [];
  const lines = source.split(/\r?\n/);

  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i];
    // Strip unescaped comments
    const line = raw.replace(/(^|[^\\])%.*/, "$1");
    const lineNum = i + 1;

    const secMatch = SECTION_RE.exec(line);
    if (secMatch) {
      items.push({
        id: `sec-${lineNum}-${secMatch[2]}`,
        kind: secMatch[1] as OutlineItem["kind"],
        title: secMatch[2].trim(),
        line: lineNum,
      });
      continue;
    }

    const macroMatch = MACRO_RE.exec(line);
    if (macroMatch) {
      items.push({
        id: `mac-${lineNum}-${macroMatch[1]}`,
        kind: "macro",
        title: macroMatch[1],
        line: lineNum,
      });
    }
  }

  return items;
}
