import { useEffect, useRef } from "react";
import { Compartment, EditorState } from "@codemirror/state";
import {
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
import { searchKeymap } from "@codemirror/search";
import { tags } from "@lezer/highlight";
import type { LaTeXDiagnostic } from "../types";

interface LaTeXEditorProps {
  value: string;
  onChange: (next: string) => void;
  diagnostics: LaTeXDiagnostic[];
  theme: "light" | "dark";
  fontSize?: number;
  jumpRequest: { line: number; seq: number } | null;
  insertRequest?: { text: string; seq: number } | null;
  onCursorLineChange: (line: number) => void;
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

const lightHighlight = HighlightStyle.define([
  { tag: tags.comment, color: "#64748b", fontStyle: "italic" },
  { tag: tags.keyword, color: "#283593", fontWeight: "600" },
  { tag: tags.typeName, color: "#00796b", fontWeight: "600" },
  { tag: tags.variableName, color: "#c2410c", fontWeight: "600" },
  { tag: tags.string, color: "#7c2d12" },
  { tag: tags.bracket, color: "#4f46e5" },
  { tag: tags.number, color: "#0369a1" },
]);

const darkHighlight = HighlightStyle.define([
  { tag: tags.comment, color: "#94a3b8", fontStyle: "italic" },
  { tag: tags.keyword, color: "#9fa8da", fontWeight: "600" },
  { tag: tags.typeName, color: "#4db6ac", fontWeight: "600" },
  { tag: tags.variableName, color: "#fb923c", fontWeight: "600" },
  { tag: tags.string, color: "#fde68a" },
  { tag: tags.bracket, color: "#818cf8" },
  { tag: tags.number, color: "#38bdf8" },
]);

function makeEditorTheme(mode: "light" | "dark", fontSize = 13.5) {
  const isDark = mode === "dark";
  return [
    EditorView.theme(
      {
        "&": {
          height: "100%",
          backgroundColor: isDark ? "#131722" : "#ffffff",
          color: isDark ? "#e2e8f0" : "#0f172a",
          fontSize: `${fontSize}px`,
          fontFamily:
            "'Cascadia Code', 'JetBrains Mono', 'SF Mono', Consolas, monospace",
        },
        ".cm-content": {
          caretColor: isDark ? "#4db6ac" : "#283593",
          padding: "12px 0",
        },
        ".cm-gutters": {
          backgroundColor: isDark ? "#171c29" : "#f8fafc",
          color: isDark ? "#64748b" : "#94a3b8",
          borderRight: isDark ? "1px solid #262e42" : "1px solid #e2e8f0",
        },
        ".cm-activeLine": {
          backgroundColor: isDark
            ? "rgba(79, 70, 229, 0.14)"
            : "rgba(57, 73, 171, 0.06)",
        },
        ".cm-activeLineGutter": {
          backgroundColor: isDark
            ? "rgba(79, 70, 229, 0.22)"
            : "rgba(57, 73, 171, 0.10)",
          color: isDark ? "#e2e8f0" : "#1e293b",
        },
        ".cm-cursor": {
          borderLeftColor: isDark ? "#4db6ac" : "#283593",
        },
      },
      { dark: isDark }
    ),
    syntaxHighlighting(isDark ? darkHighlight : lightHighlight),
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
  onCursorLineChange,
}: LaTeXEditorProps) {
  const hostRef = useRef<HTMLDivElement | null>(null);
  const viewRef = useRef<EditorView | null>(null);
  const themeCompartment = useRef(new Compartment());
  const onChangeRef = useRef(onChange);
  const onCursorRef = useRef(onCursorLineChange);
  onChangeRef.current = onChange;
  onCursorRef.current = onCursorLineChange;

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
        latex3Language,
        autocompletion({ override: [latexCompletions] }),
        keymap.of([...defaultKeymap, ...historyKeymap, ...searchKeymap]),
        EditorView.lineWrapping,
        themeCompartment.current.of(makeEditorTheme(theme, fontSize)),
        EditorView.updateListener.of((update) => {
          if (update.docChanged) {
            onChangeRef.current(update.state.doc.toString());
          }
          if (update.selectionSet || update.docChanged) {
            const head = update.state.selection.main.head;
            const line = update.state.doc.lineAt(head).number;
            onCursorRef.current(line);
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

  return (
    <div
      ref={hostRef}
      className={`editor-host ${theme === "dark" ? "editor-dark" : "editor-light"}`}
    />
  );
}
