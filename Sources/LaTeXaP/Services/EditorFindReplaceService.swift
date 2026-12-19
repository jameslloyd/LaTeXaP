import Foundation

public enum EditorFindError: LocalizedError, Equatable, Sendable {
    case invalidRegularExpression(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRegularExpression(let detail):
            return "Invalid regular expression: \(detail)"
        }
    }
}

public enum EditorFindReplaceService {
    /// Finds all non-overlapping non-empty matches of `query` in `source` according to `options`.
    public static func findMatches(
        in source: String,
        query: String,
        options: EditorFindOptions = EditorFindOptions(),
        maxMatches: Int = 5_000
    ) -> Result<[EditorFindMatch], EditorFindError> {
        guard !source.isEmpty, !query.isEmpty else {
            return .success([])
        }

        let regex: NSRegularExpression
        switch buildRegex(query: query, options: options) {
        case .success(let compiled):
            regex = compiled
        case .failure(let err):
            return .failure(err)
        }

        let nsSource = source as NSString
        let fullLength = nsSource.length
        let lineStarts = computeLineStartOffsets(nsSource)

        var matches: [EditorFindMatch] = []
        var searchLocation = 0

        while searchLocation < fullLength && matches.count < maxMatches {
            let searchRange = NSRange(location: searchLocation, length: fullLength - searchLocation)
            guard let result = regex.firstMatch(in: source, options: [], range: searchRange) else {
                break
            }
            let matchRange = result.range
            guard matchRange.location != NSNotFound else { break }

            if matchRange.length == 0 {
                // Advance past zero-width regex matches (e.g. `^` or `a*`) without looping indefinitely
                searchLocation = matchRange.location + 1
                continue
            }

            let lineNumber = lineNumberForUTF16Offset(matchRange.location, lineStarts: lineStarts)
            let matchedText = nsSource.substring(with: matchRange)
            matches.append(
                EditorFindMatch(
                    index: matches.count,
                    line: lineNumber,
                    nsRange: matchRange,
                    matchedText: matchedText
                )
            )
            searchLocation = NSMaxRange(matchRange)
        }

        return .success(matches)
    }

    /// Computes the replacement string for a single `match`.
    /// Literal searches treat `$` and `\` in `replacement` literally (essential for LaTeX commands and inline math),
    /// whereas `options.useRegex == true` expands regex capture templates (`$1`, `$2`, etc.).
    public static func replacementText(
        for match: EditorFindMatch,
        in source: String,
        query: String,
        replacement: String,
        options: EditorFindOptions
    ) -> Result<String, EditorFindError> {
        guard options.useRegex else {
            return .success(replacement)
        }

        switch buildRegex(query: query, options: options) {
        case .failure(let err):
            return .failure(err)
        case .success(let regex):
            let nsSource = source as NSString
            guard match.nsRange.location >= 0,
                  NSMaxRange(match.nsRange) <= nsSource.length,
                  let result = regex.firstMatch(in: source, options: [], range: match.nsRange),
                  result.range == match.nsRange else {
                return .success(replacement)
            }
            let icuTemplate = latexFriendlyICUTemplate(from: replacement)
            let expanded = regex.replacementString(
                for: result,
                in: source,
                offset: 0,
                template: icuTemplate
            )
            return .success(expanded)
        }
    }

    /// Replaces a single match at `matchIndex` and returns the updated source and the new range occupied by the replacement.
    public static func replaceMatch(
        at matchIndex: Int,
        matches: [EditorFindMatch],
        in source: String,
        query: String,
        replacement: String,
        options: EditorFindOptions
    ) -> Result<(updatedSource: String, replacedRange: NSRange, resolvedReplacement: String), EditorFindError> {
        guard matchIndex >= 0, matchIndex < matches.count else {
            return .success((source, NSRange(location: 0, length: 0), ""))
        }
        let target = matches[matchIndex]
        let nsSource = source as NSString
        guard target.nsRange.location >= 0,
              NSMaxRange(target.nsRange) <= nsSource.length else {
            return .success((source, NSRange(location: 0, length: 0), ""))
        }

        switch replacementText(for: target, in: source, query: query, replacement: replacement, options: options) {
        case .failure(let err):
            return .failure(err)
        case .success(let resolved):
            let updated = nsSource.replacingCharacters(in: target.nsRange, with: resolved)
            let newRange = NSRange(location: target.nsRange.location, length: (resolved as NSString).length)
            return .success((updated, newRange, resolved))
        }
    }

    /// Replaces all matches in `source`, returning the updated source, total replacement count,
    /// and ordered `EditorReplacementItem` entries so an `NSTextView` can apply them in a single undo group.
    public static func replaceAll(
        in source: String,
        query: String,
        replacement: String,
        options: EditorFindOptions = EditorFindOptions()
    ) -> Result<(updatedSource: String, count: Int, items: [EditorReplacementItem]), EditorFindError> {
        switch findMatches(in: source, query: query, options: options) {
        case .failure(let err):
            return .failure(err)
        case .success(let matches):
            guard !matches.isEmpty else {
                return .success((source, 0, []))
            }

            var items: [EditorReplacementItem] = []
            items.reserveCapacity(matches.count)

            let regexForTemplate: NSRegularExpression?
            if options.useRegex {
                switch buildRegex(query: query, options: options) {
                case .success(let r):
                    regexForTemplate = r
                case .failure(let err):
                    return .failure(err)
                }
            } else {
                regexForTemplate = nil
            }

            let icuTemplate = latexFriendlyICUTemplate(from: replacement)
            for match in matches {
                let resolved: String
                if let regex = regexForTemplate,
                   let res = regex.firstMatch(in: source, options: [], range: match.nsRange),
                   res.range == match.nsRange {
                    resolved = regex.replacementString(for: res, in: source, offset: 0, template: icuTemplate)
                } else {
                    resolved = replacement
                }
                items.append(EditorReplacementItem(nsRange: match.nsRange, replacementText: resolved))
            }

            let mutable = NSMutableString(string: source)
            for item in items.reversed() {
                mutable.replaceCharacters(in: item.nsRange, with: item.replacementText)
            }
            return .success((mutable as String, items.count, items))
        }
    }

    /// Selects the index of the first match at or after `cursorUTF16Offset`, wrapping around to `0` if past the last match.
    public static func nearestMatchIndex(for cursorUTF16Offset: Int, in matches: [EditorFindMatch]) -> Int? {
        guard !matches.isEmpty else { return nil }
        if let idx = matches.firstIndex(where: { $0.nsRange.location >= cursorUTF16Offset }) {
            return idx
        }
        return 0
    }

    // MARK: - Private Regex & Line Helpers

    /// Preserves literal LaTeX backslashes (`\emph{$1}`, `\\`, `\frac{$1}{$2}`) in regex replacement templates
    /// while supporting `$0`, `$1`..`$99` capture groups and `$$` for a literal `$` (matching VS Code / JS regex syntax).
    private static func latexFriendlyICUTemplate(from template: String) -> String {
        let escapedBackslashes = template.replacingOccurrences(of: "\\", with: "\\\\")
        return escapedBackslashes.replacingOccurrences(of: "$$", with: "\\$")
    }

    private static func buildRegex(
        query: String,
        options: EditorFindOptions
    ) -> Result<NSRegularExpression, EditorFindError> {
        let basePattern = options.useRegex ? query : NSRegularExpression.escapedPattern(for: query)

        let pattern: String
        if options.wholeWord {
            // LaTeX-aware whole-word boundary:
            // - Avoids matching inside identifiers/commands (`[A-Za-z0-9_@:*]`), e.g. searching `\section` won't match `\section*` or `\subsection`,
            //   and searching `colour` won't match `colourful`.
            let leadingBoundary: String
            if query.first == "\\" {
                leadingBoundary = #"(?<![\\A-Za-z0-9_@])"#
            } else {
                leadingBoundary = #"(?<![A-Za-z0-9_@])"#
            }
            let trailingBoundary = #"(?![A-Za-z0-9_@*])"#
            pattern = "\(leadingBoundary)(?:\(basePattern))\(trailingBoundary)"
        } else {
            pattern = basePattern
        }

        var regexOptions: NSRegularExpression.Options = [.anchorsMatchLines]
        if !options.caseSensitive {
            regexOptions.insert(.caseInsensitive)
        }

        do {
            let compiled = try NSRegularExpression(pattern: pattern, options: regexOptions)
            return .success(compiled)
        } catch {
            return .failure(.invalidRegularExpression(error.localizedDescription))
        }
    }

    private static func computeLineStartOffsets(_ nsSource: NSString) -> [Int] {
        var starts = [0]
        let len = nsSource.length
        for idx in 0..<len where nsSource.character(at: idx) == 0x000A {
            starts.append(idx + 1)
        }
        return starts
    }

    private static func lineNumberForUTF16Offset(_ offset: Int, lineStarts: [Int]) -> Int {
        var low = 0
        var high = lineStarts.count - 1
        while low <= high {
            let mid = (low + high) / 2
            if lineStarts[mid] <= offset {
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return max(1, high + 1)
    }
}
