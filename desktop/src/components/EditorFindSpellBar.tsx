import { useEffect, useId, useRef, useState, type KeyboardEvent } from "react";
import {
  ArrowRight,
  BookMarked,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  ChevronUp,
  Replace,
  Search,
  SpellCheck,
  X,
} from "lucide-react";
import {
  SPELLCHECK_LANGUAGES,
  type EditorBarMode,
  type EditorFindMatch,
  type EditorFindOptions,
  type SpellCheckLanguageId,
  type SpellingIssue,
} from "../types";

interface EditorFindSpellBarProps {
  mode: EditorBarMode;
  bufferLabel: string;
  findQuery: string;
  replaceQuery: string;
  findOptions: EditorFindOptions;
  findMatches: EditorFindMatch[];
  activeFindIndex: number | null;
  findError: string | null;
  findStatus: string | null;
  focusFindSeq: number;
  onChangeMode: (mode: EditorBarMode) => void;
  onChangeFindQuery: (next: string) => void;
  onChangeReplaceQuery: (next: string) => void;
  onChangeFindOptions: (next: EditorFindOptions) => void;
  onFindNext: () => void;
  onFindPrev: () => void;
  onReplaceCurrent: () => void;
  onReplaceAll: () => void;
  spellEnabled: boolean;
  spellLanguage: SpellCheckLanguageId;
  spellingIssues: SpellingIssue[];
  activeSpellingIndex: number | null;
  learnedWords: string[];
  ignoredWords: string[];
  onToggleSpellEnabled: (enabled: boolean) => void;
  onChangeSpellLanguage: (lang: SpellCheckLanguageId) => void;
  onSpellNext: () => void;
  onSpellPrev: () => void;
  onFocusSpellingIssue: (issue: SpellingIssue) => void;
  onApplySpellingFix: (issue: SpellingIssue, replacement: string) => void;
  onReplaceAllSpellingWord: (word: string, replacement: string) => void;
  onIgnoreWord: (word: string) => void;
  onUnignoreWord: (word: string) => void;
  onLearnWord: (word: string) => void;
  onUnlearnWord: (word: string) => void;
}

function isImeComposing(event: KeyboardEvent<HTMLInputElement>): boolean {
  return Boolean(event.nativeEvent.isComposing || event.keyCode === 229);
}

export function EditorFindSpellBar({
  mode,
  bufferLabel,
  findQuery,
  replaceQuery,
  findOptions,
  findMatches,
  activeFindIndex,
  findError,
  findStatus,
  focusFindSeq,
  onChangeMode,
  onChangeFindQuery,
  onChangeReplaceQuery,
  onChangeFindOptions,
  onFindNext,
  onFindPrev,
  onReplaceCurrent,
  onReplaceAll,
  spellEnabled,
  spellLanguage,
  spellingIssues,
  activeSpellingIndex,
  learnedWords,
  ignoredWords,
  onToggleSpellEnabled,
  onChangeSpellLanguage,
  onSpellNext,
  onSpellPrev,
  onFocusSpellingIssue,
  onApplySpellingFix,
  onReplaceAllSpellingWord,
  onIgnoreWord,
  onUnignoreWord,
  onLearnWord,
  onUnlearnWord,
}: EditorFindSpellBarProps) {
  const findInputId = useId();
  const replaceInputId = useId();
  const findInputRef = useRef<HTMLInputElement | null>(null);
  const [dictMenuOpen, setDictMenuOpen] = useState(false);

  useEffect(() => {
    if (mode === "find" || mode === "findAndReplace") {
      findInputRef.current?.focus();
      findInputRef.current?.select();
    }
  }, [mode, focusFindSeq]);

  if (!mode) return null;

  const isFindMode = mode === "find" || mode === "findAndReplace";
  const showReplace = mode === "findAndReplace";
  const activeLangMeta =
    SPELLCHECK_LANGUAGES.find((l) => l.id === spellLanguage) ??
    SPELLCHECK_LANGUAGES[0];

  const currentIssue: SpellingIssue | null =
    spellingIssues.length > 0
      ? spellingIssues[
          activeSpellingIndex != null &&
          activeSpellingIndex >= 0 &&
          activeSpellingIndex < spellingIssues.length
            ? activeSpellingIndex
            : 0
        ]
      : null;

  const duplicateIssueCount = currentIssue
    ? spellingIssues.filter((i) => i.word === currentIssue.word).length
    : 0;
  const customWordTotal = learnedWords.length + ignoredWords.length;

  const handleFindKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === "Escape") {
      event.preventDefault();
      onChangeMode(null);
      return;
    }
    if (event.key === "Enter") {
      event.preventDefault();
      if (isImeComposing(event)) return;
      if (event.shiftKey) {
        onFindPrev();
      } else {
        onFindNext();
      }
    }
  };

  const handleReplaceKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === "Escape") {
      event.preventDefault();
      onChangeMode(null);
      return;
    }
    if (event.key === "Enter") {
      event.preventDefault();
      if (isImeComposing(event)) return;
      onReplaceCurrent();
    }
  };

  return (
    <div
      className="editor-find-spell-bar"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          onChangeMode(null);
        }
      }}
    >
      {isFindMode ? (
        <div className="find-bar-stack">
          <div
            className="find-bar-row"
            role="toolbar"
            aria-label={`Find and replace in ${bufferLabel}`}
          >
            <button
              type="button"
              className="find-icon-btn"
              aria-expanded={showReplace}
              aria-label={showReplace ? "Hide replace row" : "Show replace row"}
              title={showReplace ? "Hide Replace row" : "Expand Replace row (Ctrl+H)"}
              onClick={() =>
                onChangeMode(showReplace ? "find" : "findAndReplace")
              }
            >
              {showReplace ? (
                <ChevronDown size={13} aria-hidden="true" />
              ) : (
                <ChevronRight size={13} aria-hidden="true" />
              )}
            </button>

            <div className={`find-input-shell ${findError ? "has-error" : ""}`}>
              <Search size={12} aria-hidden="true" className="find-input-icon" />
              <label htmlFor={findInputId} className="sr-only">
                Find in {bufferLabel}
              </label>
              <input
                ref={findInputRef}
                id={findInputId}
                type="text"
                className="find-text-input"
                placeholder={`Find in ${bufferLabel}...`}
                value={findQuery}
                onChange={(e) => onChangeFindQuery(e.target.value)}
                onKeyDown={handleFindKeyDown}
              />
              {findQuery && (
                <button
                  type="button"
                  className="find-clear-btn"
                  aria-label="Clear find query"
                  title="Clear"
                  onClick={() => onChangeFindQuery("")}
                >
                  <X size={11} aria-hidden="true" />
                </button>
              )}
            </div>

            <div className="find-options-group" role="group" aria-label="Search options">
              <button
                type="button"
                className="find-opt-toggle"
                aria-pressed={findOptions.caseSensitive}
                aria-label="Match case"
                title="Match Case"
                onClick={() =>
                  onChangeFindOptions({
                    ...findOptions,
                    caseSensitive: !findOptions.caseSensitive,
                  })
                }
              >
                Aa
              </button>
              <button
                type="button"
                className="find-opt-toggle"
                aria-pressed={findOptions.wholeWord}
                aria-label="Match whole word"
                title="Whole Word (LaTeX command & prose boundary aware)"
                onClick={() =>
                  onChangeFindOptions({
                    ...findOptions,
                    wholeWord: !findOptions.wholeWord,
                  })
                }
              >
                Word
              </button>
              <button
                type="button"
                className="find-opt-toggle"
                aria-pressed={findOptions.useRegex}
                aria-label="Use regular expression"
                title="Regular Expression (supports $1, $2 capture groups)"
                onClick={() =>
                  onChangeFindOptions({
                    ...findOptions,
                    useRegex: !findOptions.useRegex,
                  })
                }
              >
                .*
              </button>
            </div>

            <span className="find-match-status" role="status" aria-live="polite">
              {!findQuery
                ? "Type to search"
                : findError
                  ? "Invalid Regex"
                  : findMatches.length === 0
                    ? "No matches"
                    : `${(activeFindIndex ?? 0) + 1} of ${findMatches.length}`}
            </span>

            <div className="find-nav-group" role="group" aria-label="Navigate matches">
              <button
                type="button"
                className="find-icon-btn"
                aria-label="Previous match"
                title="Previous Match (Shift+Enter / Shift+F3)"
                disabled={findMatches.length === 0}
                onClick={onFindPrev}
              >
                <ChevronUp size={13} aria-hidden="true" />
              </button>
              <button
                type="button"
                className="find-icon-btn"
                aria-label="Next match"
                title="Next Match (Enter / F3)"
                disabled={findMatches.length === 0}
                onClick={onFindNext}
              >
                <ChevronDown size={13} aria-hidden="true" />
              </button>
            </div>

            <div className="find-bar-spacer" />

            <button
              type="button"
              className="find-mode-switch-btn"
              title={`Switch to ${activeLangMeta.displayName} Spell Checker`}
              onClick={() => onChangeMode("spellCheck")}
            >
              <SpellCheck size={12} aria-hidden="true" />
              <span>{activeLangMeta.shortBadge}</span>
            </button>

            <button
              type="button"
              className="find-icon-btn"
              aria-label="Close find bar"
              title="Close (Esc)"
              onClick={() => onChangeMode(null)}
            >
              <X size={13} aria-hidden="true" />
            </button>
          </div>

          {showReplace && (
            <div className="find-bar-row replace-row">
              <span className="find-indent-spacer" aria-hidden="true" />
              <div className="find-input-shell">
                <Replace size={12} aria-hidden="true" className="find-input-icon" />
                <label htmlFor={replaceInputId} className="sr-only">
                  Replace with
                </label>
                <input
                  id={replaceInputId}
                  type="text"
                  className="find-text-input"
                  placeholder="Replace with..."
                  value={replaceQuery}
                  onChange={(e) => onChangeReplaceQuery(e.target.value)}
                  onKeyDown={handleReplaceKeyDown}
                />
                {replaceQuery && (
                  <button
                    type="button"
                    className="find-clear-btn"
                    aria-label="Clear replacement text"
                    title="Clear"
                    onClick={() => onChangeReplaceQuery("")}
                  >
                    <X size={11} aria-hidden="true" />
                  </button>
                )}
              </div>

              <button
                type="button"
                className="tb-btn"
                disabled={findMatches.length === 0}
                title="Replace active match and advance"
                onClick={onReplaceCurrent}
              >
                Replace
              </button>
              <button
                type="button"
                className="tb-btn tb-btn-primary"
                disabled={findMatches.length === 0}
                title={`Replace all matches in ${bufferLabel} (single Undo step)`}
                onClick={onReplaceAll}
              >
                Replace All
              </button>

              {findStatus && (
                <span className="find-replace-feedback" role="status">
                  {findStatus}
                </span>
              )}
            </div>
          )}

          {findError && (
            <div className="find-error-banner" role="alert">
              {findError}
            </div>
          )}
        </div>
      ) : (
        <div className="find-bar-stack">
          <div
            className="find-bar-row"
            role="toolbar"
            aria-label={`${activeLangMeta.displayName} Spell Checker`}
          >
            <span className="spell-bar-title">
              <SpellCheck size={13} aria-hidden="true" />
              <strong>Spell Checker</strong>
            </span>

            <label className="sr-only" htmlFor="spell-lang-select">
              Spellcheck language
            </label>
            <select
              id="spell-lang-select"
              className="theme-select spell-lang-select"
              value={spellLanguage}
              onChange={(e) =>
                onChangeSpellLanguage(e.target.value as SpellCheckLanguageId)
              }
              title="Active spell check dictionary (UK English implemented first)"
            >
              {SPELLCHECK_LANGUAGES.map((lang) => (
                <option key={lang.id} value={lang.id}>
                  {lang.displayName}
                </option>
              ))}
            </select>

            <button
              type="button"
              className="find-opt-toggle"
              aria-pressed={spellEnabled}
              title="Toggle live LaTeX-aware UK English prose spellcheck (Ctrl+Alt+;)"
              onClick={() => onToggleSpellEnabled(!spellEnabled)}
            >
              Live: {spellEnabled ? "ON" : "OFF"}
            </button>

            <div className="spell-dict-dropdown-wrap">
              <button
                type="button"
                className="find-mode-switch-btn"
                aria-expanded={dictMenuOpen}
                title="Manage learned UK English words and ignored words"
                onClick={() => setDictMenuOpen((v) => !v)}
              >
                <BookMarked size={12} aria-hidden="true" />
                <span>Custom Words ({customWordTotal})</span>
              </button>

              {dictMenuOpen && (
                <div className="spell-dict-popover">
                  <div className="spell-dict-popover-head">
                    <strong>{activeLangMeta.displayName} Custom Words</strong>
                    <button
                      type="button"
                      className="find-icon-btn"
                      aria-label="Close custom words list"
                      onClick={() => setDictMenuOpen(false)}
                    >
                      <X size={12} aria-hidden="true" />
                    </button>
                  </div>
                  {customWordTotal === 0 ? (
                    <p className="spell-dict-empty">
                      Words added with “+ Dictionary” or “Ignore” appear here so
                      you can remove them anytime.
                    </p>
                  ) : (
                    <div className="spell-dict-lists scroller">
                      {learnedWords.length > 0 && (
                        <div>
                          <div className="spell-dict-section-label">
                            Learned Dictionary ({learnedWords.length})
                          </div>
                          {learnedWords.map((w) => (
                            <div key={`learn-${w}`} className="spell-dict-item">
                              <code>{w}</code>
                              <button
                                type="button"
                                className="icon-btn"
                                onClick={() => onUnlearnWord(w)}
                              >
                                Remove
                              </button>
                            </div>
                          ))}
                        </div>
                      )}
                      {ignoredWords.length > 0 && (
                        <div>
                          <div className="spell-dict-section-label">
                            Ignored Words ({ignoredWords.length})
                          </div>
                          {ignoredWords.map((w) => (
                            <div key={`ign-${w}`} className="spell-dict-item">
                              <code>{w}</code>
                              <button
                                type="button"
                                className="icon-btn"
                                onClick={() => onUnignoreWord(w)}
                              >
                                Remove
                              </button>
                            </div>
                          ))}
                        </div>
                      )}
                    </div>
                  )}
                </div>
              )}
            </div>

            <div className="find-bar-spacer" />

            <button
              type="button"
              className="find-mode-switch-btn"
              title="Switch to Find & Replace (Ctrl+F)"
              onClick={() => onChangeMode("find")}
            >
              <Search size={12} aria-hidden="true" />
              <span>Find</span>
            </button>

            <button
              type="button"
              className="find-icon-btn"
              aria-label="Close spell checker bar"
              title="Close (Esc)"
              onClick={() => onChangeMode(null)}
            >
              <X size={13} aria-hidden="true" />
            </button>
          </div>

          <div className="find-bar-row spell-inspector-row">
            {!spellEnabled ? (
              <div className="spell-clean-status">
                <span>
                  {activeLangMeta.displayName} prose spellcheck is currently off.
                </span>
                <button
                  type="button"
                  className="tb-btn tb-btn-primary"
                  onClick={() => onToggleSpellEnabled(true)}
                >
                  Enable {activeLangMeta.displayName}
                </button>
              </div>
            ) : currentIssue ? (
              <>
                <div className="find-nav-group" role="group" aria-label="Step spelling issues">
                  <button
                    type="button"
                    className="find-icon-btn"
                    aria-label="Previous spelling issue"
                    title="Previous Spelling Issue"
                    onClick={onSpellPrev}
                  >
                    <ChevronUp size={13} aria-hidden="true" />
                  </button>
                  <span className="find-match-status" role="status">
                    {(spellingIssues.indexOf(currentIssue) ?? 0) + 1}/
                    {spellingIssues.length}
                  </span>
                  <button
                    type="button"
                    className="find-icon-btn"
                    aria-label="Next spelling issue"
                    title="Next Spelling Issue"
                    onClick={onSpellNext}
                  >
                    <ChevronDown size={13} aria-hidden="true" />
                  </button>
                </div>

                <button
                  type="button"
                  className="spell-word-pill"
                  title={`Locate "${currentIssue.word}" on line ${currentIssue.line}`}
                  onClick={() => onFocusSpellingIssue(currentIssue)}
                >
                  <strong>“{currentIssue.word}”</strong>
                  <span>Ln {currentIssue.line}</span>
                </button>

                <ArrowRight size={11} aria-hidden="true" className="spell-arrow" />

                <div className="spell-suggestions-strip scroller">
                  {currentIssue.suggestions.length === 0 ? (
                    <span className="find-match-status">
                      No UK suggestions
                    </span>
                  ) : (
                    <>
                      {currentIssue.suggestions.slice(0, 4).map((sug, idx) => (
                        <button
                          key={sug}
                          type="button"
                          className={`tb-btn ${idx === 0 ? "tb-btn-primary" : ""}`}
                          title={`Replace "${currentIssue.word}" with "${sug}"`}
                          onClick={() => onApplySpellingFix(currentIssue, sug)}
                        >
                          {sug}
                        </button>
                      ))}
                      {duplicateIssueCount > 1 && currentIssue.suggestions[0] && (
                        <button
                          type="button"
                          className="tb-btn"
                          title={`Replace all ${duplicateIssueCount} occurrences with "${currentIssue.suggestions[0]}"`}
                          onClick={() =>
                            onReplaceAllSpellingWord(
                              currentIssue.word,
                              currentIssue.suggestions[0]
                            )
                          }
                        >
                          All {duplicateIssueCount} → {currentIssue.suggestions[0]}
                        </button>
                      )}
                    </>
                  )}
                </div>

                <div className="find-bar-spacer" />

                <button
                  type="button"
                  className="tb-btn"
                  title={`Ignore "${currentIssue.word}"`}
                  onClick={() => onIgnoreWord(currentIssue.word)}
                >
                  Ignore
                </button>
                <button
                  type="button"
                  className="tb-btn"
                  title={`Add "${currentIssue.word}" to ${activeLangMeta.displayName} dictionary`}
                  onClick={() => onLearnWord(currentIssue.word)}
                >
                  + Dictionary
                </button>
              </>
            ) : (
              <div className="spell-clean-status" role="status">
                <CheckCircle2 size={13} className="spell-ok-icon" aria-hidden="true" />
                <span>
                  No {activeLangMeta.displayName} spelling issues found in prose
                  (LaTeX commands &amp; math masked).
                </span>
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
