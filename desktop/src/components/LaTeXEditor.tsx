import { useEffect, useRef, useState } from "react";
import {
  Compartment,
  EditorState,
  RangeSetBuilder,
  StateEffect,
  StateField,
} from "@codemirror/state";
import {
  Decoration,
  type DecorationSet,
  EditorView,
  highlightActiveLine,
  highlightActiveLineGutter,
  keymap,
  lineNumbers,
} from "@codemirror/view";
import { defaultKeymap, history, historyKeymap } from "@codemirror/commands";
import {
  HighlightStyle,
  StreamLanguage,
  syntaxHighlighting,
} from "@codemirror/language";
import {
  autocompletion,
  type Completion,
  type CompletionContext,
} from "@codemirror/autocomplete";
import { lintGutter, setDiagnostics, type Diagnostic } from "@codemirror/lint";
import { tags } from "@lezer/highlight";
import type {
  EditorFindMatch,
  EditorReplacementItem,
  EditorThemeId,
  LaTeXDiagnostic,
  SpellingIssue,
} from "../types";

export interface ClipboardImagePaste {
  dataUrl: string;
  base64: string;
  fileName: string;
  anchor: { x: number; y: number };
}

interface OverlayDecorationPayload {
  findMatches: EditorFindMatch[];
  activeFindIndex: number | null;
  spellingIssues: SpellingIssue[];
  activeSpellingRange: { from: number; to: number } | null;
}

const setOverlaysEffect = StateEffect.define<OverlayDecorationPayload>();

const findMatchMark = Decoration.mark({ class: "cm-find-match" });
const activeFindMatchMark = Decoration.mark({ class: "cm-find-match-active" });
const spellErrorMark = Decoration.mark({ class: "cm-spell-error" });
const activeSpellErrorMark = Decoration.mark({
  class: "cm-spell-error cm-spell-error-active",
});

const overlayDecorationsField = StateField.define<DecorationSet>({
  create() {
    return Decoration.none;
  },
  update(decorations, tr) {
    let next = decorations.map(tr.changes);
    for (const effect of tr.effects) {
      if (effect.is(setOverlaysEffect)) {
        const docLen = tr.state.doc.length;
        const entries: Array<{ from: number; to: number; deco: Decoration }> =
          [];
        const {
          findMatches,
          activeFindIndex,
          spellingIssues,
          activeSpellingRange,
        } = effect.value;

        for (let i = 0; i < findMatches.length; i += 1) {
          const m = findMatches[i];
          if (m.from >= 0 && m.to > m.from && m.to <= docLen) {
            entries.push({
              from: m.from,
              to: m.to,
              deco: i === activeFindIndex ? activeFindMatchMark : findMatchMark,
            });
          }
        }

        for (const issue of spellingIssues) {
          if (issue.from >= 0 && issue.to > issue.from && issue.to <= docLen) {
            const isActive =
              activeSpellingRange != null &&
              activeSpellingRange.from === issue.from &&
              activeSpellingRange.to === issue.to;
            entries.push({
              from: issue.from,
              to: issue.to,
              deco: isActive ? activeSpellErrorMark : spellErrorMark,
            });
          }
        }

        entries.sort((a, b) => a.from - b.from || a.to - b.to);
        const builder = new RangeSetBuilder<Decoration>();
        for (const entry of entries) {
          builder.add(entry.from, entry.to, entry.deco);
        }
        next = builder.finish();
      }
    }
    return next;
  },
  provide: (f) => EditorView.decorations.from(f),
});

interface LaTeXEditorProps {
  value: string;
  onChange: (next: string) => void;
  diagnostics: LaTeXDiagnostic[];
  theme: EditorThemeId;
  fontSize?: number;
  jumpRequest: { line: number; seq: number } | null;
  insertRequest?: { text: string; seq: number } | null;
  replaceRequest?: {
    items: EditorReplacementItem[];
    selectAfter?: { from: number; to: number } | null;
    seq: number;
  } | null;
  focusRangeRequest?: { from: number; to: number; seq: number } | null;
  findMatches?: EditorFindMatch[];
  activeFindIndex?: number | null;
  spellingIssues?: SpellingIssue[];
  activeSpellingRange?: { from: number; to: number } | null;
  onCursorLineChange: (line: number) => void;
  onSelectionChange?: (selectedText: string, headOffset: number) => void;
  onOpenFindBar?: (withReplace: boolean) => void;
  onFindNext?: () => void;
  onFindPrev?: () => void;
  onApplySpellingFix?: (issue: SpellingIssue, replacement: string) => void;
  onReplaceAllSpellingWord?: (word: string, replacement: string) => void;
  onIgnoreSpellingWord?: (word: string) => void;
  onLearnSpellingWord?: (word: string) => void;
  onPasteImage?: (payload: ClipboardImagePaste) => void;
}

const latex3Language = StreamLanguage.define({
  name: "latex3",
  startState: () => ({ inMath: false }),
  token(stream, state) {
    if (stream.match(/^%.*/)) {
      return "comment";
    }
    if (stream.match(/^\$\$/)) {
      state.inMath = !state.inMath;
      return "keyword";
    }
    if (stream.match(/^\$/)) {
      state.inMath = !state.inMath;
      return "keyword";
    }
    if (stream.match(/^#{1,2}[1-9]/)) {
      return "variableName";
    }
    // expl3 functions & variables (e.g. \cs_new:Npn, \l_tmpa_tl, \ExplSyntaxOn)
    if (
      stream.match(
        /^\\(?:ExplSyntaxOn|ExplSyntaxOff|NewDocumentCommand|RenewDocumentCommand|DeclareDocumentCommand|[a-zA-Z]+_[a-zA-Z0-9_]+(?::[a-zA-Z]+)?)/
      )
    ) {
      return "typeName";
    }
    // Standard LaTeX control sequences
    if (stream.match(/^\\(?:[a-zA-Z@]+|.)/)) {
      return "keyword";
    }
    if (stream.match(/^[{}[\]]/)) {
      return "bracket";
    }
    if (stream.match(/^[0-9]+(?:\.[0-9]+)?/)) {
      return "number";
    }
    stream.next();
    return state.inMath ? "string" : null;
  },
});

const LATEX_COMPLETIONS: Completion[] = [
  { label: "\\section{}", type: "keyword", apply: "\\section{}" },
  { label: "\\subsection{}", type: "keyword", apply: "\\subsection{}" },
  { label: "\\subsubsection{}", type: "keyword", apply: "\\subsubsection{}" },
  { label: "\\begin{equation}", type: "keyword", apply: "\\begin{equation}\n  \n\\end{equation}" },
  { label: "\\begin{align}", type: "keyword", apply: "\\begin{align}\n  \n\\end{align}" },
  { label: "\\begin{itemize}", type: "keyword", apply: "\\begin{itemize}\n  \\item \n\\end{itemize}" },
  { label: "\\begin{figure}", type: "keyword", apply: "\\begin{figure}[htbp]\n  \\centering\n  \\includegraphics[width=0.8\\textwidth]{figures/}\n  \\caption{}\n  \\label{fig:}\n\\end{figure}" },
  { label: "\\usepackage{}", type: "keyword", apply: "\\usepackage{}" },
  { label: "\\textbf{}", type: "keyword", apply: "\\textbf{}" },
  { label: "\\textit{}", type: "keyword", apply: "\\textit{}" },
  { label: "\\cite{}", type: "keyword", apply: "\\cite{}" },
  { label: "\\ExplSyntaxOn", type: "type", apply: "\\ExplSyntaxOn\n\n\\ExplSyntaxOff" },
  { label: "\\NewDocumentCommand", type: "type", apply: "\\NewDocumentCommand{\\cmd}{ m }\n  {\n    #1\n  }" },
  { label: "\\cs_new:Npn", type: "type", apply: "\\cs_new:Npn \\module_func:n #1\n  {\n    #1\n  }" },
  { label: "\\tl_new:N", type: "type", apply: "\\tl_new:N \\l_tmpa_tl" },
  { label: "\\int_new:N", type: "type", apply: "\\int_new:N \\l_tmpa_int" },
];

function latexCompletions(context: CompletionContext) {
  const word = context.matchBefore(/\\[a-zA-Z_:@]*/);
  if (!word || (word.from === word.to && !context.explicit)) {
    return null;
  }
  return {
    from: word.from,
    options: LATEX_COMPLETIONS,
  };
}

interface CodeMirrorPalette {
  isDark: boolean;
  bg: string;
  fg: string;
  caret: string;
  gutterBg: string;
  gutterFg: string;
  gutterBorder: string;
  activeLine: string;
  activeLineGutterBg: string;
  activeLineGutterFg: string;
  selectionBg: string;
  comment: string;
  keyword: string;
  typeName: string;
  variableName: string;
  string: string;
  bracket: string;
  number: string;
}

const THEME_PALETTES: Record<EditorThemeId, CodeMirrorPalette> = {
  studioLight: {
    isDark: false,
    bg: "#ffffff",
    fg: "#0f172a",
    caret: "#283593",
    gutterBg: "#f1f5f9",
    gutterFg: "#64748b",
    gutterBorder: "#e2e8f0",
    activeLine: "rgba(57, 73, 171, 0.06)",
    activeLineGutterBg: "rgba(57, 73, 171, 0.12)",
    activeLineGutterFg: "#0f172a",
    selectionBg: "rgba(189, 217, 255, 0.65)",
    comment: "#455973",
    keyword: "#035cad",
    typeName: "#6b21bd",
    variableName: "#bf123d",
    string: "#0a7366",
    bracket: "#1c40c2",
    number: "#b54508",
  },
  solarizedLight: {
    isDark: false,
    bg: "#fdf6e3",
    fg: "#657b83",
    caret: "#073642",
    gutterBg: "#eee8d5",
    gutterFg: "#93a1a1",
    gutterBorder: "#d7d0bd",
    activeLine: "#eee8d5",
    activeLineGutterBg: "#e2dbc6",
    activeLineGutterFg: "#073642",
    selectionBg: "rgba(211, 203, 183, 0.65)",
    comment: "#93a1a1",
    keyword: "#268bd2",
    typeName: "#6c71c4",
    variableName: "#d33682",
    string: "#2aa198",
    bracket: "#859900",
    number: "#cb4b16",
  },
  sepiaPaper: {
    isDark: false,
    bg: "#faf4e8",
    fg: "#2c221e",
    caret: "#2c221e",
    gutterBg: "#f3ebdc",
    gutterFg: "#877869",
    gutterBorder: "#ded2be",
    activeLine: "#f2e9d8",
    activeLineGutterBg: "#e9deca",
    activeLineGutterFg: "#2c221e",
    selectionBg: "rgba(219, 198, 168, 0.65)",
    comment: "#7e7162",
    keyword: "#1c4e94",
    typeName: "#682a92",
    variableName: "#a81c30",
    string: "#146c54",
    bracket: "#7a2e0e",
    number: "#b0520c",
  },
  studioDark: {
    isDark: true,
    bg: "#131722",
    fg: "#e2e8f0",
    caret: "#4db6ac",
    gutterBg: "#171c29",
    gutterFg: "#64748b",
    gutterBorder: "#262e42",
    activeLine: "rgba(79, 70, 229, 0.14)",
    activeLineGutterBg: "rgba(79, 70, 229, 0.22)",
    activeLineGutterFg: "#e2e8f0",
    selectionBg: "rgba(46, 92, 166, 0.55)",
    comment: "#94a3b8",
    keyword: "#78c2ff",
    typeName: "#d6a6ff",
    variableName: "#ff7a94",
    string: "#57dbc7",
    bracket: "#a6b8ff",
    number: "#ffad59",
  },
  dracula: {
    isDark: true,
    bg: "#282a36",
    fg: "#f8f8f2",
    caret: "#ff79c6",
    gutterBg: "#21222c",
    gutterFg: "#6272a4",
    gutterBorder: "#44475a",
    activeLine: "#343746",
    activeLineGutterBg: "#343746",
    activeLineGutterFg: "#f8f8f2",
    selectionBg: "rgba(68, 71, 90, 0.85)",
    comment: "#6272a4",
    keyword: "#8be9fd",
    typeName: "#bd93f9",
    variableName: "#ffb86c",
    string: "#f1fa8c",
    bracket: "#ff79c6",
    number: "#50fa7b",
  },
  monokai: {
    isDark: true,
    bg: "#272822",
    fg: "#f8f8f2",
    caret: "#f8f8f0",
    gutterBg: "#1f201b",
    gutterFg: "#90908a",
    gutterBorder: "#3e3d32",
    activeLine: "#34352d",
    activeLineGutterBg: "#34352d",
    activeLineGutterFg: "#f8f8f2",
    selectionBg: "rgba(73, 72, 62, 0.85)",
    comment: "#75715e",
    keyword: "#66d9ef",
    typeName: "#ae81ff",
    variableName: "#fd971f",
    string: "#e6db74",
    bracket: "#f92672",
    number: "#a6e22e",
  },
  nord: {
    isDark: true,
    bg: "#2e3440",
    fg: "#d8dee9",
    caret: "#88c0d0",
    gutterBg: "#272c36",
    gutterFg: "#81a1c1",
    gutterBorder: "#434c5e",
    activeLine: "#3b4252",
    activeLineGutterBg: "#3b4252",
    activeLineGutterFg: "#eceff4",
    selectionBg: "rgba(67, 76, 94, 0.85)",
    comment: "#7b88a1",
    keyword: "#88c0d0",
    typeName: "#b48ead",
    variableName: "#d08770",
    string: "#a3be8c",
    bracket: "#81a1c1",
    number: "#ebcb8b",
  },
  solarizedDark: {
    isDark: true,
    bg: "#002b36",
    fg: "#93a1a1",
    caret: "#fdf6e3",
    gutterBg: "#00232c",
    gutterFg: "#586e75",
    gutterBorder: "#124856",
    activeLine: "#073642",
    activeLineGutterBg: "#073642",
    activeLineGutterFg: "#eee8d5",
    selectionBg: "rgba(7, 54, 66, 0.90)",
    comment: "#657b83",
    keyword: "#268bd2",
    typeName: "#6c71c4",
    variableName: "#d33682",
    string: "#2aa198",
    bracket: "#859900",
    number: "#cb4b16",
  },
};

function makeEditorTheme(themeId: EditorThemeId, fontSize = 13.5) {
  const p = THEME_PALETTES[themeId] ?? THEME_PALETTES.studioDark;
  const highlightStyle = HighlightStyle.define([
    { tag: tags.comment, color: p.comment, fontStyle: "italic" },
    { tag: tags.keyword, color: p.keyword, fontWeight: "600" },
    { tag: tags.typeName, color: p.typeName, fontWeight: "600" },
    { tag: tags.variableName, color: p.variableName, fontWeight: "600" },
    { tag: tags.string, color: p.string },
    { tag: tags.bracket, color: p.bracket, fontWeight: "600" },
    { tag: tags.number, color: p.number },
  ]);

  return [
    EditorView.theme(
      {
        "&": {
          height: "100%",
          backgroundColor: p.bg,
          color: p.fg,
          fontSize: `${fontSize}px`,
          fontFamily:
            "'Cascadia Code', 'JetBrains Mono', 'SF Mono', Consolas, monospace",
        },
        ".cm-content": {
          caretColor: p.caret,
          padding: "12px 0",
        },
        "&.cm-focused .cm-selectionBackground, ::selection": {
          backgroundColor: `${p.selectionBg} !important`,
        },
        ".cm-selectionBackground": {
          backgroundColor: p.selectionBg,
        },
        ".cm-gutters": {
          backgroundColor: p.gutterBg,
          color: p.gutterFg,
          borderRight: `1px solid ${p.gutterBorder}`,
        },
        ".cm-activeLine": {
          backgroundColor: p.activeLine,
        },
        ".cm-activeLineGutter": {
          backgroundColor: p.activeLineGutterBg,
          color: p.activeLineGutterFg,
        },
        ".cm-cursor": {
          borderLeftColor: p.caret,
        },
      },
      { dark: p.isDark }
    ),
    syntaxHighlighting(highlightStyle),
  ];
}

export function LaTeXEditor({
  value,
  onChange,
  diagnostics,
  theme,
  fontSize = 13.5,
  jumpRequest,
  insertRequest,
  replaceRequest,
  focusRangeRequest,
  findMatches = [],
  activeFindIndex = null,
  spellingIssues = [],
  activeSpellingRange = null,
  onCursorLineChange,
  onSelectionChange,
  onOpenFindBar,
  onFindNext,
  onFindPrev,
  onApplySpellingFix,
  onReplaceAllSpellingWord,
  onIgnoreSpellingWord,
  onLearnSpellingWord,
  onPasteImage,
}: LaTeXEditorProps) {
  const hostRef = useRef<HTMLDivElement | null>(null);
  const viewRef = useRef<EditorView | null>(null);
  const themeCompartment = useRef(new Compartment());
  const onChangeRef = useRef(onChange);
  const onCursorRef = useRef(onCursorLineChange);
  const onSelectionRef = useRef(onSelectionChange);
  const onOpenFindRef = useRef(onOpenFindBar);
  const onFindNextRef = useRef(onFindNext);
  const onFindPrevRef = useRef(onFindPrev);
  const onPasteImageRef = useRef(onPasteImage);
  const spellingIssuesRef = useRef<SpellingIssue[]>(spellingIssues);

  const [spellContextMenu, setSpellContextMenu] = useState<{
    x: number;
    y: number;
    issue: SpellingIssue;
    duplicateCount: number;
  } | null>(null);

  onChangeRef.current = onChange;
  onCursorRef.current = onCursorLineChange;
  onSelectionRef.current = onSelectionChange;
  onOpenFindRef.current = onOpenFindBar;
  onFindNextRef.current = onFindNext;
  onFindPrevRef.current = onFindPrev;
  onPasteImageRef.current = onPasteImage;
  spellingIssuesRef.current = spellingIssues;

  useEffect(() => {
    if (!spellContextMenu) return;
    const dismiss = () => setSpellContextMenu(null);
    const onKey = (e: globalThis.KeyboardEvent) => {
      if (e.key === "Escape") setSpellContextMenu(null);
    };
    window.addEventListener("click", dismiss);
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("click", dismiss);
      window.removeEventListener("keydown", onKey);
    };
  }, [spellContextMenu]);

  useEffect(() => {
    if (!hostRef.current) return;
    const state = EditorState.create({
      doc: value,
      extensions: [
        lineNumbers(),
        highlightActiveLineGutter(),
        highlightActiveLine(),
        history(),
        lintGutter(),
        overlayDecorationsField,
        latex3Language,
        autocompletion({ override: [latexCompletions] }),
        keymap.of([
          {
            key: "Mod-f",
            run: () => {
              if (onOpenFindRef.current) {
                onOpenFindRef.current(false);
                return true;
              }
              return false;
            },
          },
          {
            key: "Mod-h",
            run: () => {
              if (onOpenFindRef.current) {
                onOpenFindRef.current(true);
                return true;
              }
              return false;
            },
          },
          {
            key: "Mod-Alt-f",
            run: () => {
              if (onOpenFindRef.current) {
                onOpenFindRef.current(true);
                return true;
              }
              return false;
            },
          },
          {
            key: "F3",
            run: () => {
              if (onFindNextRef.current) {
                onFindNextRef.current();
                return true;
              }
              return false;
            },
          },
          {
            key: "Shift-F3",
            run: () => {
              if (onFindPrevRef.current) {
                onFindPrevRef.current();
                return true;
              }
              return false;
            },
          },
          {
            key: "Mod-g",
            run: () => {
              if (onFindNextRef.current) {
                onFindNextRef.current();
                return true;
              }
              return false;
            },
          },
          {
            key: "Mod-Alt-g",
            run: () => {
              if (onFindPrevRef.current) {
                onFindPrevRef.current();
                return true;
              }
              return false;
            },
          },
          ...defaultKeymap,
          ...historyKeymap,
        ]),
        EditorView.lineWrapping,
        EditorView.domEventHandlers({
          contextmenu(event, view) {
            const issues = spellingIssuesRef.current;
            if (!issues || issues.length === 0) return false;
            const pos = view.posAtCoords({ x: event.clientX, y: event.clientY });
            if (pos == null) return false;
            const hit = issues.find((i) => pos >= i.from && pos <= i.to);
            if (!hit) return false;

            event.preventDefault();
            const duplicateCount = issues.filter(
              (i) => i.word === hit.word
            ).length;
            const clampedX = Math.min(
              event.clientX,
              Math.max(16, window.innerWidth - 260)
            );
            const clampedY = Math.min(
              event.clientY,
              Math.max(16, window.innerHeight - 240)
            );
            setSpellContextMenu({
              x: clampedX,
              y: clampedY,
              issue: hit,
              duplicateCount,
            });
            return true;
          },
          paste(event, view) {
            const items = event.clipboardData?.items;
            if (!items || !onPasteImageRef.current) return false;
            const imageItem = Array.from(items).find((item) =>
              item.type.startsWith("image/")
            );
            if (!imageItem) return false;
            const file = imageItem.getAsFile();
            if (!file) return false;

            event.preventDefault();
            const headPos = view.state.selection.main.head;
            const coords = view.coordsAtPos(headPos);
            const anchor = coords
              ? { x: coords.left, y: coords.bottom }
              : { x: 260, y: 180 };

            const now = new Date();
            const pad = (n: number) => String(n).padStart(2, "0");
            const ext = imageItem.type.includes("jpeg") ? "jpg" : "png";
            const fileName = `pasted-figure-${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}-${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}.${ext}`;

            const reader = new FileReader();
            reader.onload = () => {
              const dataUrl = String(reader.result ?? "");
              const comma = dataUrl.indexOf(",");
              const base64 = comma >= 0 ? dataUrl.slice(comma + 1) : "";
              if (base64) {
                onPasteImageRef.current?.({ dataUrl, base64, fileName, anchor });
              }
            };
            reader.readAsDataURL(file);
            return true;
          },
        }),
        themeCompartment.current.of(makeEditorTheme(theme, fontSize)),
        EditorView.updateListener.of((update) => {
          if (update.docChanged) {
            onChangeRef.current(update.state.doc.toString());
          }
          if (update.selectionSet || update.docChanged) {
            const sel = update.state.selection.main;
            const line = update.state.doc.lineAt(sel.head).number;
            onCursorRef.current(line);
            const selectedText =
              sel.from < sel.to
                ? update.state.doc.sliceString(sel.from, sel.to)
                : "";
            onSelectionRef.current?.(selectedText, sel.from);
          }
        }),
      ],
    });

    const view = new EditorView({
      state,
      parent: hostRef.current,
    });
    viewRef.current = view;

    return () => {
      view.destroy();
      viewRef.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Sync external document replacements (template switch / file open)
  useEffect(() => {
    const view = viewRef.current;
    if (!view) return;
    const current = view.state.doc.toString();
    if (current !== value) {
      view.dispatch({
        changes: { from: 0, to: current.length, insert: value },
      });
    }
  }, [value]);

  // Update theme & font size compartment cleanly without recreating the editor
  useEffect(() => {
    const view = viewRef.current;
    if (!view) return;
    view.dispatch({
      effects: themeCompartment.current.reconfigure(makeEditorTheme(theme, fontSize)),
    });
  }, [theme, fontSize]);

  // Push Tectonic diagnostics into CodeMirror gutter + squiggles
  useEffect(() => {
    const view = viewRef.current;
    if (!view) return;
    const doc = view.state.doc;
    const cmDiagnostics: Diagnostic[] = [];
    for (const d of diagnostics) {
      if (d.line == null) continue;
      const clampedLine = Math.min(Math.max(d.line, 1), doc.lines);
      const lineObj = doc.line(clampedLine);
      cmDiagnostics.push({
        from: lineObj.from,
        to: Math.max(lineObj.from, lineObj.to),
        severity: d.severity === "error" ? "error" : "warning",
        message: d.message,
      });
    }
    view.dispatch(setDiagnostics(view.state, cmDiagnostics));
  }, [diagnostics]);

  // Jump to line on Outline click / Diagnostic click / Backward SyncTeX
  useEffect(() => {
    const view = viewRef.current;
    if (!view || !jumpRequest) return;
    const doc = view.state.doc;
    const clampedLine = Math.min(Math.max(jumpRequest.line, 1), doc.lines);
    const lineObj = doc.line(clampedLine);
    view.dispatch({
      selection: { anchor: lineObj.from },
      effects: EditorView.scrollIntoView(lineObj.from, { y: "center" }),
    });
    view.focus();
  }, [jumpRequest]);

  // Insert snippet at current caret position (preserving undo history)
  useEffect(() => {
    const view = viewRef.current;
    if (!view || !insertRequest) return;
    const { from, to } = view.state.selection.main;
    view.dispatch({
      changes: { from, to, insert: insertRequest.text },
      selection: { anchor: from + insertRequest.text.length },
      scrollIntoView: true,
    });
    view.focus();
  }, [insertRequest]);

  // Apply single or batch Find & Replace / Spellcheck replacements in one undoable CodeMirror transaction
  useEffect(() => {
    const view = viewRef.current;
    if (!view || !replaceRequest || replaceRequest.items.length === 0) return;
    const docLen = view.state.doc.length;
    const validChanges = replaceRequest.items.filter(
      (item) => item.from >= 0 && item.to >= item.from && item.to <= docLen
    );
    if (validChanges.length === 0) return;
    view.dispatch({
      changes: validChanges,
      ...(replaceRequest.selectAfter
        ? {
            selection: {
              anchor: replaceRequest.selectAfter.from,
              head: replaceRequest.selectAfter.to,
            },
            effects: EditorView.scrollIntoView(
              replaceRequest.selectAfter.from,
              { y: "center" }
            ),
          }
        : {}),
    });
  }, [replaceRequest]);

  // Scroll to active Find match or Spelling issue without stealing focus from the Find bar input
  useEffect(() => {
    const view = viewRef.current;
    if (!view || !focusRangeRequest) return;
    const docLen = view.state.doc.length;
    const from = Math.max(0, Math.min(focusRangeRequest.from, docLen));
    const to = Math.max(from, Math.min(focusRangeRequest.to, docLen));
    view.dispatch({
      selection: { anchor: from, head: to },
      effects: EditorView.scrollIntoView(from, { y: "center" }),
    });
  }, [focusRangeRequest]);

  // Push Find & Replace match highlights and UK English spelling squiggles into CodeMirror
  useEffect(() => {
    const view = viewRef.current;
    if (!view) return;
    view.dispatch({
      effects: setOverlaysEffect.of({
        findMatches,
        activeFindIndex,
        spellingIssues,
        activeSpellingRange,
      }),
    });
  }, [findMatches, activeFindIndex, spellingIssues, activeSpellingRange]);

  const isDarkTheme = (THEME_PALETTES[theme] ?? THEME_PALETTES.studioDark).isDark;

  return (
    <>
      <div
        ref={hostRef}
        className={`editor-host ${isDarkTheme ? "editor-dark" : "editor-light"}`}
      />
      {spellContextMenu && (
        <div
          className="spell-context-menu"
          role="menu"
          aria-label="English (UK) spelling suggestions"
          style={{ left: spellContextMenu.x, top: spellContextMenu.y }}
          onClick={(e) => e.stopPropagation()}
        >
          <div className="spell-context-header">
            Spelling (English UK) — “{spellContextMenu.issue.word}”
          </div>
          {spellContextMenu.issue.suggestions.length === 0 ? (
            <div className="spell-context-empty">No UK English suggestions</div>
          ) : (
            <>
              {spellContextMenu.issue.suggestions.slice(0, 5).map((sug) => (
                <button
                  key={sug}
                  type="button"
                  role="menuitem"
                  className="spell-context-item"
                  onClick={() => {
                    onApplySpellingFix?.(spellContextMenu.issue, sug);
                    setSpellContextMenu(null);
                  }}
                >
                  Replace with <strong>“{sug}”</strong>
                </button>
              ))}
              {spellContextMenu.duplicateCount > 1 &&
                spellContextMenu.issue.suggestions[0] && (
                  <button
                    type="button"
                    role="menuitem"
                    className="spell-context-item"
                    onClick={() => {
                      onReplaceAllSpellingWord?.(
                        spellContextMenu.issue.word,
                        spellContextMenu.issue.suggestions[0]
                      );
                      setSpellContextMenu(null);
                    }}
                  >
                    Replace All ({spellContextMenu.duplicateCount}) with{" "}
                    <strong>“{spellContextMenu.issue.suggestions[0]}”</strong>
                  </button>
                )}
            </>
          )}
          <div className="spell-context-divider" />
          <button
            type="button"
            role="menuitem"
            className="spell-context-item"
            onClick={() => {
              onIgnoreSpellingWord?.(spellContextMenu.issue.word);
              setSpellContextMenu(null);
            }}
          >
            Ignore “{spellContextMenu.issue.word}”
          </button>
          <button
            type="button"
            role="menuitem"
            className="spell-context-item"
            onClick={() => {
              onLearnSpellingWord?.(spellContextMenu.issue.word);
              setSpellContextMenu(null);
            }}
          >
            Add “{spellContextMenu.issue.word}” to English (UK) Dictionary
          </button>
        </div>
      )}
    </>
  );
}
