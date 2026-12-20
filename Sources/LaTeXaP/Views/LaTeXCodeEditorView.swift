import AppKit
import SwiftUI

@MainActor
public final class LaTeXSyntaxHighlighter {
    public static let shared = LaTeXSyntaxHighlighter()

    private let expl3CommandRegex: NSRegularExpression?
    private let standardCommandRegex: NSRegularExpression?
    private let envRegex: NSRegularExpression?
    private let inlineMathRegex: NSRegularExpression?
    private let argumentTokenRegex: NSRegularExpression?
    private let commentRegex: NSRegularExpression?
    private var cachedFontKey: String = ""
    private var cachedRegularFont: NSFont?
    private var cachedSemiboldFont: NSFont?

    private init() {
        // expl3 commands: \module_func:arg or \l_module_var_tl or \g_... or \c_... or \__module_...
        self.expl3CommandRegex = try? NSRegularExpression(
            pattern: #"\\(?:[a-zA-Z@]+_[a-zA-Z0-9_@]+(?::[a-zA-Z]*)?|ExplSyntaxOn|ExplSyntaxOff|NewDocumentCommand|ProvideDocumentCommand|DeclareDocumentCommand|NewExpandableDocumentCommand|NewDocumentEnvironment|DeclareDocumentEnvironment|IfBooleanTF|IfBooleanT|IfBooleanF|IfNoValueTF|IfValueTF)"#
        )
        self.standardCommandRegex = try? NSRegularExpression(
            pattern: #"\\[a-zA-Z@]+\*?"#
        )
        self.envRegex = try? NSRegularExpression(
            pattern: #"\\(?:begin|end|documentclass|usepackage)\b(?:\[[^\]]*\])?\{([^}]*)\}"#
        )
        self.inlineMathRegex = try? NSRegularExpression(
            pattern: #"\$[^$\n]+\$|\\\([^\n]+\\\)"#
        )
        self.argumentTokenRegex = try? NSRegularExpression(
            pattern: #"#{1,2}[1-9]"#
        )
        self.commentRegex = try? NSRegularExpression(
            pattern: #"(?<!\\)%.*$"#,
            options: [.anchorsMatchLines]
        )
    }

    public static func resolveFont(name: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if let font = NSFont(name: trimmed, size: size) {
                if weight == .semibold || weight == .bold {
                    return NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
                }
                return font
            }
            let descriptor = NSFontDescriptor(fontAttributes: [.family: trimmed])
            if let familyFont = NSFont(descriptor: descriptor, size: size) {
                if weight == .semibold || weight == .bold {
                    return NSFontManager.shared.convert(familyFont, toHaveTrait: .boldFontMask)
                }
                return familyFont
            }
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    private func resolvedFonts(name: String, size: CGFloat) -> (base: NSFont, bold: NSFont) {
        let key = "\(name)|\(size)"
        if key == cachedFontKey, let reg = cachedRegularFont, let bold = cachedSemiboldFont {
            return (reg, bold)
        }
        let reg = Self.resolveFont(name: name, size: size, weight: .regular)
        let bold = Self.resolveFont(name: name, size: size, weight: .semibold)
        cachedFontKey = key
        cachedRegularFont = reg
        cachedSemiboldFont = bold
        return (reg, bold)
    }

    public func highlight(
        textStorage: NSTextStorage,
        fontSize: CGFloat = 13.5,
        fontName: String = "",
        theme: EditorTheme? = nil,
        lightBackground: Bool = true,
        targetRange: NSRange? = nil
    ) {
        let nsString: NSString = textStorage.mutableString
        let totalLength = nsString.length
        guard totalLength > 0 else { return }

        let effectiveRange: NSRange
        if let target = targetRange {
            let safeLoc = min(max(0, target.location), totalLength)
            let safeEnd = min(max(safeLoc, target.location + max(0, target.length)), totalLength)
            let clamped = NSRange(location: safeLoc, length: safeEnd - safeLoc)
            effectiveRange = nsString.paragraphRange(for: clamped)
            guard effectiveRange.length > 0 else { return }
        } else {
            effectiveRange = NSRange(location: 0, length: totalLength)
        }

        // Slice ONLY the target paragraph(s) before passing to Swift NSRegularExpression so Foundation
        // bridges ~100 bytes instead of copying a 50 KB+ NSTextStorage backing buffer 6 times per keystroke.
        let slice = effectiveRange.length == totalLength
            ? (nsString as String)
            : nsString.substring(with: effectiveRange)
        let sliceFullRange = NSRange(location: 0, length: effectiveRange.length)
        let baseOffset = effectiveRange.location

        let fonts = resolvedFonts(name: fontName, size: fontSize)
        let baseFont = fonts.base
        let boldFont = fonts.bold

        let resolvedTheme = theme ?? (lightBackground ? .studioLight : .studioDark)
        let palette = EditorColorPalette.palette(for: resolvedTheme)

        textStorage.beginEditing()
        textStorage.setAttributes([
            .font: baseFont,
            .foregroundColor: palette.baseText
        ], range: effectiveRange)

        // 1. Inline math ($...$)
        inlineMathRegex?.enumerateMatches(in: slice, range: sliceFullRange) { match, _, _ in
            guard let r = match?.range else { return }
            textStorage.addAttribute(
                .foregroundColor,
                value: palette.mathColor,
                range: NSRange(location: baseOffset + r.location, length: r.length)
            )
        }

        // 2. Standard LaTeX commands (\section, \alpha, etc.)
        standardCommandRegex?.enumerateMatches(in: slice, range: sliceFullRange) { match, _, _ in
            guard let r = match?.range else { return }
            textStorage.addAttribute(
                .foregroundColor,
                value: palette.standardCommandColor,
                range: NSRange(location: baseOffset + r.location, length: r.length)
            )
        }

        // 3. Environments & packages (\begin{...}, \usepackage{...})
        envRegex?.enumerateMatches(in: slice, range: sliceFullRange) { match, _, _ in
            guard let match = match else { return }
            let fullMatchRange = NSRange(location: baseOffset + match.range.location, length: match.range.length)
            textStorage.addAttributes([
                .foregroundColor: palette.environmentCommandColor,
                .font: boldFont
            ], range: fullMatchRange)
            if match.numberOfRanges >= 2 {
                let argRange = match.range(at: 1)
                if argRange.location != NSNotFound {
                    textStorage.addAttribute(
                        .foregroundColor,
                        value: palette.environmentArgumentColor,
                        range: NSRange(location: baseOffset + argRange.location, length: argRange.length)
                    )
                }
            }
        }

        // 4. LaTeX3 (expl3 & xparse) commands (\cs_new:Npn, \int_eval:n, \l_tmpa_tl, \NewDocumentCommand)
        expl3CommandRegex?.enumerateMatches(in: slice, range: sliceFullRange) { match, _, _ in
            guard let r = match?.range else { return }
            textStorage.addAttributes([
                .foregroundColor: palette.expl3CommandColor,
                .font: boldFont
            ], range: NSRange(location: baseOffset + r.location, length: r.length))
        }

        // 5. Macro parameters (#1, ##1)
        argumentTokenRegex?.enumerateMatches(in: slice, range: sliceFullRange) { match, _, _ in
            guard let r = match?.range else { return }
            textStorage.addAttributes([
                .foregroundColor: palette.parameterColor,
                .font: boldFont
            ], range: NSRange(location: baseOffset + r.location, length: r.length))
        }

        // 6. Comments (% ...) override everything on the rest of the line
        commentRegex?.enumerateMatches(in: slice, range: sliceFullRange) { match, _, _ in
            guard let r = match?.range else { return }
            textStorage.addAttributes([
                .foregroundColor: palette.commentColor,
                .font: baseFont
            ], range: NSRange(location: baseOffset + r.location, length: r.length))
        }

        textStorage.endEditing()
    }
}

public final class LineNumberGutterView: NSRulerView {
    public var diagnosticsByLine: [Int: DiagnosticSeverity] = [:] {
        didSet { needsDisplay = true }
    }
    public var currentCursorLine: Int = 1 {
        didSet {
            if oldValue != currentCursorLine {
                needsDisplay = true
            }
        }
    }
    public var editorTheme: EditorTheme = .studioLight {
        didSet {
            if oldValue != editorTheme {
                lightBackground = editorTheme.isLight
                needsDisplay = true
            }
        }
    }
    public var lightBackground: Bool = true {
        didSet {
            if oldValue != lightBackground {
                needsDisplay = true
            }
        }
    }

    public var lineStartOffsets: [Int] = [0]

    public static func computeLineStartOffsets(for nsString: NSString) -> [Int] {
        let len = nsString.length
        var starts: [Int] = [0]
        guard len > 0 else { return starts }
        starts.reserveCapacity(max(32, len / 48))

        var searchStart = 0
        while searchStart < len {
            let found = nsString.range(
                of: "\n",
                options: .literal,
                range: NSRange(location: searchStart, length: len - searchStart)
            )
            if found.location == NSNotFound {
                break
            }
            let nextStart = found.location + 1
            starts.append(nextStart)
            searchStart = nextStart
        }
        return starts
    }

    public static func applyIncrementalEdit(
        to lineStarts: inout [Int],
        editLocation: Int,
        replacedLength: Int,
        insertedLength: Int,
        mightAffectNewlines: Bool,
        nsString: NSString
    ) {
        if mightAffectNewlines || lineStarts.isEmpty {
            lineStarts = computeLineStartOffsets(for: nsString)
            return
        }
        let delta = insertedLength - replacedLength
        guard delta != 0 else { return }
        // Binary search for first line start strictly after editLocation
        var low = 0
        var high = lineStarts.count
        while low < high {
            let mid = (low + high) / 2
            if lineStarts[mid] <= editLocation {
                low = mid + 1
            } else {
                high = mid
            }
        }
        for idx in low..<lineStarts.count {
            lineStarts[idx] += delta
        }
    }

    public static func lineNumber(forUTF16Offset offset: Int, in lineStarts: [Int]) -> Int {
        guard !lineStarts.isEmpty else { return 1 }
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

    public init(textView: NSTextView) {
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 46
        self.clipsToBounds = true
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView = self.clientView as? NSTextView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer
        else { return }

        let palette = EditorColorPalette.palette(for: editorTheme)
        let gutterBounds = NSRect(x: 0, y: bounds.minY, width: ruleThickness, height: bounds.height)
        NSBezierPath(rect: gutterBounds).addClip()

        palette.gutterBackground.setFill()
        gutterBounds.fill()

        // Subtle separator line on right edge of gutter
        let sepRect = NSRect(x: ruleThickness - 1, y: gutterBounds.minY, width: 1, height: gutterBounds.height)
        palette.gutterSeparator.setFill()
        sepRect.fill()

        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: textView.visibleRect, in: textContainer)
        let visibleCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)

        let nsString = textView.string as NSString
        let textOffset = textView.textContainerInset.height - textView.visibleRect.origin.y

        // Resolve line number at visibleCharRange.location in O(log N) via cached UTF-16 line offsets
        var lineNumber: Int
        if lineStartOffsets.count > 1 || nsString.length == 0 {
            lineNumber = Self.lineNumber(forUTF16Offset: visibleCharRange.location, in: lineStartOffsets)
        } else {
            lineNumber = 1
            var index = 0
            while index < visibleCharRange.location && index < nsString.length {
                let lineRange = nsString.lineRange(for: NSRange(location: index, length: 0))
                index = NSMaxRange(lineRange)
                if index <= visibleCharRange.location {
                    lineNumber += 1
                }
            }
        }

        var charIndex = visibleCharRange.location
        let maxCharIndex = NSMaxRange(visibleCharRange)

        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        let activeFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold)

        while charIndex < maxCharIndex && charIndex < nsString.length {
            let lineCharRange = nsString.lineRange(for: NSRange(location: charIndex, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: charIndex)
            var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            lineRect.origin.y += textOffset

            let isCurrent = (lineNumber == currentCursorLine)
            let severity = diagnosticsByLine[lineNumber]

            if isCurrent {
                palette.gutterActiveRowBackground.setFill()
                NSRect(x: 0, y: lineRect.minY, width: ruleThickness - 1, height: lineRect.height).fill()
            }

            // Draw diagnostic indicator dot or row highlight
            if let severity = severity {
                let markerColor: NSColor = severity == .error ? .systemRed : (severity == .warning ? .systemOrange : .systemBlue)
                let dotRect = NSRect(x: 6, y: lineRect.midY - 3.5, width: 7, height: 7)
                let path = NSBezierPath(ovalIn: dotRect)
                markerColor.setFill()
                path.fill()
            }

            let labelColor: NSColor
            if severity == .error {
                labelColor = .systemRed
            } else if severity == .warning {
                labelColor = .systemOrange
            } else if isCurrent {
                labelColor = palette.gutterActiveLabel
            } else {
                labelColor = palette.gutterLabel
            }

            let attrs: [NSAttributedString.Key: Any] = [
                .font: isCurrent ? activeFont : font,
                .foregroundColor: labelColor
            ]
            let label = "\(lineNumber)" as NSString
            let labelSize = label.size(withAttributes: attrs)
            let drawPoint = NSPoint(
                x: ruleThickness - labelSize.width - 8,
                y: lineRect.minY + (lineRect.height - labelSize.height) / 2.0
            )
            label.draw(at: drawPoint, withAttributes: attrs)

            charIndex = NSMaxRange(lineCharRange)
            lineNumber += 1
        }
    }
}

// MARK: - Autocomplete Floating Popup Window & Controller

@MainActor
public final class AutoCompletePopupController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private var panel: NSPanel?
    private var tableView: NSTableView?
    private var detailLabel: NSTextField?
    public private(set) var items: [LaTeXCompletionItem] = []
    public var onAcceptItem: ((LaTeXCompletionItem) -> Void)?

    public var isVisible: Bool {
        panel?.isVisible ?? false
    }

    public var selectedItem: LaTeXCompletionItem? {
        guard let tableView = tableView,
              tableView.selectedRow >= 0,
              tableView.selectedRow < items.count
        else { return items.first }
        return items[tableView.selectedRow]
    }

    public override init() {
        super.init()
        setupPanel()
    }

    private func setupPanel() {
        let panelRect = NSRect(x: 0, y: 0, width: 410, height: 224)
        let panel = NSPanel(
            contentRect: panelRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false

        let visualEffect = NSVisualEffectView(frame: panelRect)
        visualEffect.material = .menu
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 8
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 1
        visualEffect.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 26, width: panelRect.width, height: panelRect.height - 26))
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.autoresizingMask = [.width, .height]

        let table = NSTableView(frame: scrollView.bounds)
        table.headerView = nil
        table.rowHeight = 24
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.allowsEmptySelection = false
        table.target = self
        table.doubleAction = #selector(handleDoubleClick(_:))

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("CompletionCol"))
        col.width = panelRect.width - 16
        table.addTableColumn(col)

        table.dataSource = self
        table.delegate = self

        scrollView.documentView = table
        visualEffect.addSubview(scrollView)

        // Footer bar showing full description + Tab/Return hint
        let footerSep = NSBox(frame: NSRect(x: 0, y: 25, width: panelRect.width, height: 1))
        footerSep.boxType = .separator
        footerSep.autoresizingMask = [.width]
        visualEffect.addSubview(footerSep)

        let detail = NSTextField(labelWithString: "")
        detail.frame = NSRect(x: 8, y: 4, width: panelRect.width - 16, height: 17)
        detail.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        detail.textColor = NSColor.secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        detail.autoresizingMask = [.width]
        visualEffect.addSubview(detail)

        panel.contentView = visualEffect
        self.panel = panel
        self.tableView = table
        self.detailLabel = detail
    }

    @objc private func handleDoubleClick(_ sender: Any?) {
        if let item = selectedItem {
            onAcceptItem?(item)
        }
    }

    public func show(items: [LaTeXCompletionItem], at screenPoint: NSPoint, parentWindow: NSWindow?) {
        guard !items.isEmpty, let panel = panel, let tableView = tableView else {
            hide()
            return
        }
        self.items = items
        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        tableView.scrollRowToVisible(0)
        updateFooterDetail()

        let visibleRows = min(items.count, 8)
        let panelHeight = CGFloat(visibleRows) * 26.0 + 30.0
        let panelWidth: CGFloat = 420.0

        var origin = NSPoint(x: screenPoint.x, y: screenPoint.y - panelHeight - 4)
        if let screenFrame = (parentWindow?.screen ?? NSScreen.main)?.visibleFrame {
            if origin.y < screenFrame.minY {
                // Flip above cursor line if near bottom of screen
                origin.y = screenPoint.y + 20
            }
            if origin.x + panelWidth > screenFrame.maxX {
                origin.x = max(screenFrame.minX + 8, screenFrame.maxX - panelWidth - 8)
            }
        }

        panel.setFrame(NSRect(origin: origin, size: NSSize(width: panelWidth, height: panelHeight)), display: true)
        if !panel.isVisible {
            if let parentWindow = parentWindow {
                parentWindow.addChildWindow(panel, ordered: .above)
            }
            panel.orderFront(nil)
        }
    }

    public func hide() {
        guard let panel = panel, panel.isVisible else { return }
        if let parent = panel.parent {
            parent.removeChildWindow(panel)
        }
        panel.orderOut(nil)
    }

    public func moveSelection(delta: Int) {
        guard let tableView = tableView, !items.isEmpty else { return }
        let current = max(0, tableView.selectedRow)
        let next = (current + delta + items.count) % items.count
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
        updateFooterDetail()
    }

    private func updateFooterDetail() {
        if let selected = selectedItem {
            detailLabel?.stringValue = "\(selected.detail)  •  ⇥ Tab / ↩ Return to insert"
        } else {
            detailLabel?.stringValue = ""
        }
    }

    public func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        updateFooterDetail()
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < items.count else { return nil }
        let item = items[row]

        let cellID = NSUserInterfaceItemIdentifier("LaTeXCompletionCell")
        let container = NSTableCellView()
        container.identifier = cellID

        // Badge label (expl3, xparse, env, math, pkg, user)
        let badge = NSTextField(labelWithString: item.category.uppercased())
        badge.font = NSFont.monospacedSystemFont(ofSize: 9.5, weight: .bold)
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 4
        let badgeColor = Self.color(for: item.category)
        badge.textColor = badgeColor
        badge.layer?.backgroundColor = badgeColor.withAlphaComponent(0.15).cgColor
        badge.translatesAutoresizingMaskIntoConstraints = false

        // Trigger command title
        let titleField = NSTextField(labelWithString: item.displayTitle)
        titleField.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .semibold)
        titleField.textColor = NSColor.labelColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.translatesAutoresizingMaskIntoConstraints = false

        // Signature preview
        let sigField = NSTextField(labelWithString: item.signature)
        sigField.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        sigField.textColor = NSColor.secondaryLabelColor
        sigField.lineBreakMode = .byTruncatingTail
        sigField.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(badge)
        container.addSubview(titleField)
        container.addSubview(sigField)

        NSLayoutConstraint.activate([
            badge.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            badge.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: 48),

            titleField.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 8),
            titleField.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            sigField.leadingAnchor.constraint(equalTo: titleField.trailingAnchor, constant: 6),
            sigField.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -8),
            sigField.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])

        return container
    }

    private static func color(for category: String) -> NSColor {
        switch category {
        case "expl3": return .systemPurple
        case "xparse": return .systemIndigo
        case "env": return .systemTeal
        case "math": return .systemBlue
        case "pkg": return .systemOrange
        case "python": return .systemYellow
        case "bib": return .systemPink
        case "ref": return .systemCyan
        case "user": return .systemGreen
        default: return .secondaryLabelColor
        }
    }
}

// MARK: - Custom NSTextView withInline Ghost Text & Auto-Pair

@MainActor
private final class SpellingMenuPayload: NSObject {
    let issue: SpellingIssue
    let replacement: String?

    init(issue: SpellingIssue, replacement: String?) {
        self.issue = issue
        self.replacement = replacement
    }
}

public enum ClipboardImagePayload {
    case fileURL(URL)
    case pngData(Data)
}

public final class LaTeXEditorTextView: NSTextView {
    public var onDropImageFile: ((URL) -> Void)?
    public var onPasteImage: ((ClipboardImagePayload, NSRect, NSView) -> Void)?
    public var onDropFontFiles: (([URL]) -> Void)?
    public var onDropBibFile: ((URL) -> Void)?
    public var activeSpellingIssues: [SpellingIssue] = []
    public var onApplySpellingFix: ((SpellingIssue, String) -> Void)?
    public var onReplaceAllSpellingWord: ((String, String) -> Void)?
    public var onIgnoreSpellingWord: ((String) -> Void)?
    public var onLearnSpellingWord: ((String) -> Void)?
    public var onOpenFindBar: ((Bool) -> Void)?
    public var onFindNext: (() -> Void)?
    public var onFindPrevious: (() -> Void)?
    public var onUseSelectionForFind: (() -> Void)?
    public var onFlushPendingEdits: (() -> Void)?
    public var editorFontSize: CGFloat = 13.5 {
        didSet {
            if oldValue != editorFontSize {
                needsDisplay = true
            }
        }
    }
    public var editorFontName: String = "" {
        didSet {
            if oldValue != editorFontName {
                needsDisplay = true
            }
        }
    }
    public var editorTheme: EditorTheme = .studioLight {
        didSet {
            if oldValue != editorTheme {
                lightBackground = editorTheme.isLight
                needsDisplay = true
            }
        }
    }
    public var lightBackground: Bool = true {
        didSet {
            if oldValue != lightBackground {
                needsDisplay = true
            }
        }
    }

    public var ghostSuffix: String = "" {
        didSet {
            if oldValue != ghostSuffix {
                invalidateActiveLineHighlight()
            }
        }
    }

    fileprivate var pendingEditedRange: NSRange?
    fileprivate var pendingReplacedLength: Int = 0
    fileprivate var pendingInsertedLength: Int = 0
    fileprivate var pendingEditTouchedNewline: Bool = false
    private var lastActiveHighlightRect: NSRect = .null

    public override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        let oldHasNewline: Bool = {
            guard affectedCharRange.length > 0, let storage = self.textStorage else { return false }
            let ms = storage.mutableString
            guard NSMaxRange(affectedCharRange) <= ms.length else { return true }
            return ms.range(of: "\n", options: .literal, range: affectedCharRange).location != NSNotFound ||
                   ms.range(of: "\r", options: .literal, range: affectedCharRange).location != NSNotFound
        }()
        let allowed = super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        if allowed {
            let newLen = (replacementString as NSString?)?.length ?? 0
            let newHasNewline = (replacementString?.contains("\n") == true) || (replacementString?.contains("\r") == true)
            let postRange = NSRange(location: max(0, affectedCharRange.location), length: max(0, newLen))
            if let existing = pendingEditedRange {
                let minLoc = min(existing.location, postRange.location)
                let maxEnd = max(NSMaxRange(existing), NSMaxRange(postRange))
                pendingEditedRange = NSRange(location: minLoc, length: max(0, maxEnd - minLoc))
                pendingEditTouchedNewline = true
            } else {
                pendingEditedRange = postRange
                pendingReplacedLength = affectedCharRange.length
                pendingInsertedLength = newLen
                pendingEditTouchedNewline = oldHasNewline || newHasNewline
            }
        }
        return allowed
    }

    public func invalidateActiveLineHighlight() {
        if !lastActiveHighlightRect.isNull {
            setNeedsDisplay(lastActiveHighlightRect.insetBy(dx: 0, dy: -2))
        }
        if let currentRect = computeCurrentActiveLineRect() {
            lastActiveHighlightRect = currentRect
            setNeedsDisplay(currentRect.insetBy(dx: 0, dy: -2))
        } else {
            lastActiveHighlightRect = .null
        }
    }

    private func computeCurrentActiveLineRect() -> NSRect? {
        let sel = selectedRange()
        guard sel.length == 0, let layoutManager = self.layoutManager else { return nil }
        let nsString = self.string as NSString
        guard sel.location <= nsString.length && nsString.length > 0 else { return nil }
        let safeCharIdx = min(sel.location, max(0, nsString.length - 1))
        let glyphIdx = layoutManager.glyphIndexForCharacter(at: safeCharIdx)
        var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIdx, effectiveRange: nil)
        guard lineRect.height > 0 else { return nil }
        lineRect.origin.y += textContainerInset.height
        lineRect.origin.x = 0
        lineRect.size.width = bounds.width
        return lineRect
    }

    public override func paste(_ sender: Any?) {
        if let onPasteImage, let payload = Self.extractClipboardImagePayload(from: NSPasteboard.general) {
            onFlushPendingEdits?()
            let cursorRect = cursorAnchorRectInView()
            onPasteImage(payload, cursorRect, self)
            return
        }
        super.paste(sender)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command) {
            onFlushPendingEdits?()
        }
        return super.performKeyEquivalent(with: event)
    }

    public override func resignFirstResponder() -> Bool {
        onFlushPendingEdits?()
        return super.resignFirstResponder()
    }

    private func cursorAnchorRectInView() -> NSRect {
        let sel = selectedRange()
        let screenRect = firstRect(forCharacterRange: sel, actualRange: nil)
        if let win = window, screenRect != .zero {
            let windowRect = win.convertFromScreen(screenRect)
            let localRect = convert(windowRect, from: nil)
            if bounds.intersects(localRect) || localRect.width >= 0 {
                return NSRect(
                    x: localRect.origin.x,
                    y: localRect.origin.y,
                    width: max(localRect.width, 2),
                    height: max(localRect.height, 16)
                )
            }
        }
        return NSRect(x: bounds.midX, y: bounds.midY, width: 2, height: 16)
    }

    static func extractClipboardImagePayload(from pasteboard: NSPasteboard) -> ClipboardImagePayload? {
        let allowedExts: Set<String> = ["png", "jpg", "jpeg", "pdf", "tiff", "tif"]
        let readOptions: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: readOptions) as? [URL],
           let firstImage = urls.first(where: { $0.isFileURL && allowedExts.contains($0.pathExtension.lowercased()) }) {
            return .fileURL(firstImage)
        }

        // If the pasteboard contains plain text (normal copy/paste of code or prose), let NSTextView paste text.
        if let plain = pasteboard.string(forType: .string), !plain.isEmpty {
            return nil
        }

        if let pngData = pasteboard.data(forType: .png), !pngData.isEmpty {
            return .pngData(pngData)
        }
        if let tiffData = pasteboard.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiffData),
           let pngData = rep.representation(using: .png, properties: [:]) {
            return .pngData(pngData)
        }
        if let image = NSImage(pasteboard: pasteboard),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let pngData = rep.representation(using: .png, properties: [:]) {
            return .pngData(pngData)
        }
        return nil
    }

    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pboard = sender.draggingPasteboard
        let readOptions: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        if let urls = pboard.readObjects(forClasses: [NSURL.self], options: readOptions) as? [URL],
           !urls.isEmpty {
            let fileURLs = urls.filter { $0.isFileURL }
            let fontURLs = fileURLs.filter { ["ttf", "otf", "ttc"].contains($0.pathExtension.lowercased()) }
            if !fontURLs.isEmpty {
                onDropFontFiles?(fontURLs)
                return true
            }
            if let first = fileURLs.first {
                let ext = first.pathExtension.lowercased()
                if ext == "bib" {
                    onDropBibFile?(first)
                    return true
                }
                if ["png", "jpg", "jpeg", "pdf", "tiff"].contains(ext) {
                    onDropImageFile?(first)
                    return true
                }
            }
        }
        return super.performDragOperation(sender)
    }

    public override func performFindPanelAction(_ sender: Any?) {
        handleFindActionTag((sender as? NSMenuItem)?.tag ?? (sender as? NSControl)?.tag ?? Int(NSFindPanelAction.showFindPanel.rawValue))
    }

    public override func performTextFinderAction(_ sender: Any?) {
        let rawTag = (sender as? NSMenuItem)?.tag ?? (sender as? NSControl)?.tag ?? NSTextFinder.Action.showFindInterface.rawValue
        switch NSTextFinder.Action(rawValue: rawTag) {
        case .showReplaceInterface, .replace, .replaceAll, .replaceAndFind:
            onOpenFindBar?(true)
        case .nextMatch:
            onFindNext?()
        case .previousMatch:
            onFindPrevious?()
        case .setSearchString:
            onUseSelectionForFind?()
        default:
            onOpenFindBar?(false)
        }
    }

    private func handleFindActionTag(_ tag: Int) {
        switch UInt(max(0, tag)) {
        case NSFindPanelAction.next.rawValue:
            onFindNext?()
        case NSFindPanelAction.previous.rawValue:
            onFindPrevious?()
        case NSFindPanelAction.setFindString.rawValue:
            onUseSelectionForFind?()
        case NSFindPanelAction.replace.rawValue,
             NSFindPanelAction.replaceAll.rawValue,
             NSFindPanelAction.replaceAndFind.rawValue,
             12: // NSTextFinder.Action.showReplaceInterface
            onOpenFindBar?(true)
        default:
            onOpenFindBar?(false)
        }
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        let baseMenu = super.menu(for: event) ?? NSMenu()
        guard !activeSpellingIssues.isEmpty else { return baseMenu }

        let viewPoint = convert(event.locationInWindow, from: nil)
        let charIndex = characterIndexForInsertion(at: viewPoint)
        guard let issue = activeSpellingIssues.first(where: { NSLocationInRange(charIndex, $0.nsRange) }) else {
            return baseMenu
        }

        var itemsToPrepend: [NSMenuItem] = []
        let headerItem = NSMenuItem(title: "Spelling (\(issue.language.displayName))", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        itemsToPrepend.append(headerItem)

        if issue.suggestions.isEmpty {
            let noneItem = NSMenuItem(title: "No UK English Suggestions", action: nil, keyEquivalent: "")
            noneItem.isEnabled = false
            itemsToPrepend.append(noneItem)
        } else {
            for suggestion in issue.suggestions.prefix(5) {
                let item = NSMenuItem(
                    title: "Replace with “\(suggestion)”",
                    action: #selector(handleApplySpellingSuggestion(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = SpellingMenuPayload(issue: issue, replacement: suggestion)
                itemsToPrepend.append(item)
            }

            if let topSuggestion = issue.suggestions.first,
               activeSpellingIssues.filter({ $0.word == issue.word }).count > 1 {
                let replaceAllItem = NSMenuItem(
                    title: "Replace All “\(issue.word)” with “\(topSuggestion)”",
                    action: #selector(handleReplaceAllSpellingWord(_:)),
                    keyEquivalent: ""
                )
                replaceAllItem.target = self
                replaceAllItem.representedObject = SpellingMenuPayload(issue: issue, replacement: topSuggestion)
                itemsToPrepend.append(replaceAllItem)
            }
        }

        itemsToPrepend.append(NSMenuItem.separator())

        let ignoreItem = NSMenuItem(
            title: "Ignore “\(issue.word)”",
            action: #selector(handleIgnoreSpellingWord(_:)),
            keyEquivalent: ""
        )
        ignoreItem.target = self
        ignoreItem.representedObject = SpellingMenuPayload(issue: issue, replacement: nil)
        itemsToPrepend.append(ignoreItem)

        let learnItem = NSMenuItem(
            title: "Add “\(issue.word)” to \(issue.language.displayName) Dictionary",
            action: #selector(handleLearnSpellingWord(_:)),
            keyEquivalent: ""
        )
        learnItem.target = self
        learnItem.representedObject = SpellingMenuPayload(issue: issue, replacement: nil)
        itemsToPrepend.append(learnItem)
        itemsToPrepend.append(NSMenuItem.separator())

        for (idx, item) in itemsToPrepend.enumerated() {
            baseMenu.insertItem(item, at: idx)
        }
        return baseMenu
    }

    @objc private func handleApplySpellingSuggestion(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? SpellingMenuPayload,
              let replacement = payload.replacement else { return }
        onApplySpellingFix?(payload.issue, replacement)
    }

    @objc private func handleReplaceAllSpellingWord(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? SpellingMenuPayload,
              let replacement = payload.replacement else { return }
        onReplaceAllSpellingWord?(payload.issue.word, replacement)
    }

    @objc private func handleIgnoreSpellingWord(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? SpellingMenuPayload else { return }
        onIgnoreSpellingWord?(payload.issue.word)
    }

    @objc private func handleLearnSpellingWord(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? SpellingMenuPayload else { return }
        onLearnSpellingWord?(payload.issue.word)
    }

    public override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)

        // Highlight active cursor line across the editor width when no selection is active
        if let lineRect = computeCurrentActiveLineRect() {
            lastActiveHighlightRect = lineRect
            let clipped = lineRect.intersection(rect)
            if !clipped.isNull && !clipped.isEmpty {
                let palette = EditorColorPalette.palette(for: editorTheme)
                palette.activeLineBackground.setFill()
                clipped.fill()
            }
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // Draw inline ghost completion preview right after the caret when cursor is at the end of the line token
        guard !ghostSuffix.isEmpty,
              let layoutManager = self.layoutManager
        else { return }

        let sel = selectedRange()
        guard sel.length == 0 else { return }

        let nsString = self.string as NSString
        guard sel.location <= nsString.length else { return }

        // Only draw ghost text if cursor is at end of line (or only whitespace follows on the line)
        let lineRange = nsString.lineRange(for: NSRange(location: sel.location, length: 0))
        let remainderLen = NSMaxRange(lineRange) - sel.location
        if remainderLen > 0 {
            let remainder = nsString.substring(with: NSRange(location: sel.location, length: remainderLen))
            if !remainder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return
            }
        }

        let editorFont = LaTeXSyntaxHighlighter.resolveFont(name: editorFontName, size: editorFontSize, weight: .regular)
        let glyphIndex = layoutManager.glyphIndexForCharacter(at: max(0, sel.location - 1))
        let charPoint: NSPoint
        if sel.location == 0 {
            charPoint = NSPoint(x: textContainerInset.width + 5, y: textContainerInset.height)
        } else {
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let loc = layoutManager.location(forGlyphAt: glyphIndex)
            let prevChar = nsString.substring(with: NSRange(location: sel.location - 1, length: 1)) as NSString
            let advance = prevChar.size(withAttributes: [.font: editorFont]).width
            charPoint = NSPoint(
                x: textContainerInset.width + lineRect.origin.x + loc.x + advance,
                y: textContainerInset.height + lineRect.origin.y
            )
        }

        // Only render the first line of the ghost suffix inline so multiline completions stay clean
        let firstLineGhost = ghostSuffix.components(separatedBy: .newlines).first ?? ghostSuffix
        let palette = EditorColorPalette.palette(for: editorTheme)
        let ghostAttrs: [NSAttributedString.Key: Any] = [
            .font: editorFont,
            .foregroundColor: palette.ghostText
        ]
        (firstLineGhost as NSString).draw(at: charPoint, withAttributes: ghostAttrs)
    }
}

public struct LaTeXCodeEditorView: NSViewRepresentable {
    @Binding public var text: String
    @Binding public var cursorLine: Int
    @Binding public var jumpToLineRequest: Int?
    @Binding public var pendingInsertion: EditorInsertionRequest?
    @Binding public var pendingReplacement: EditorReplacementRequest?
    @Binding public var pendingFocusRange: EditorFocusRangeRequest?
    public var diagnostics: [LaTeXDiagnostic]
    public var fontSize: CGFloat
    public var fontName: String
    public var customFonts: [CustomFontRecord]
    public var bibEntries: [BibEntry]
    public var spellingIssues: [SpellingIssue]
    public var spellCheckEnabled: Bool
    public var activeSpellingIssueRange: NSRange?
    public var findMatches: [EditorFindMatch]
    public var activeFindMatchIndex: Int?
    public var editorTheme: EditorTheme
    public var lightBackground: Bool
    public var onDropImageFile: ((URL) -> Void)?
    public var onPasteImage: ((ClipboardImagePayload, NSRect, NSView) -> Void)?
    public var onDropFontFiles: (([URL]) -> Void)?
    public var onDropBibFile: ((URL) -> Void)?
    public var onApplySpellingFix: ((SpellingIssue, String) -> Void)?
    public var onReplaceAllSpellingWord: ((String, String) -> Void)?
    public var onIgnoreSpellingWord: ((String) -> Void)?
    public var onLearnSpellingWord: ((String) -> Void)?
    public var onSelectionContextChange: ((String, Int) -> Void)?
    public var onOpenFindBar: ((Bool) -> Void)?
    public var onFindNext: (() -> Void)?
    public var onFindPrevious: (() -> Void)?
    public var onUseSelectionForFind: (() -> Void)?
    public var registerTextFlushHandler: ((@escaping () -> Void) -> Void)?

    public init(
        text: Binding<String>,
        cursorLine: Binding<Int>,
        jumpToLineRequest: Binding<Int?>,
        pendingInsertion: Binding<EditorInsertionRequest?> = .constant(nil),
        pendingReplacement: Binding<EditorReplacementRequest?> = .constant(nil),
        pendingFocusRange: Binding<EditorFocusRangeRequest?> = .constant(nil),
        diagnostics: [LaTeXDiagnostic],
        fontSize: CGFloat = 13.5,
        fontName: String = "",
        customFonts: [CustomFontRecord] = [],
        bibEntries: [BibEntry] = [],
        spellingIssues: [SpellingIssue] = [],
        spellCheckEnabled: Bool = false,
        activeSpellingIssueRange: NSRange? = nil,
        findMatches: [EditorFindMatch] = [],
        activeFindMatchIndex: Int? = nil,
        editorTheme: EditorTheme? = nil,
        lightBackground: Bool = true,
        onDropImageFile: ((URL) -> Void)? = nil,
        onPasteImage: ((ClipboardImagePayload, NSRect, NSView) -> Void)? = nil,
        onDropFontFiles: (([URL]) -> Void)? = nil,
        onDropBibFile: ((URL) -> Void)? = nil,
        onApplySpellingFix: ((SpellingIssue, String) -> Void)? = nil,
        onReplaceAllSpellingWord: ((String, String) -> Void)? = nil,
        onIgnoreSpellingWord: ((String) -> Void)? = nil,
        onLearnSpellingWord: ((String) -> Void)? = nil,
        onSelectionContextChange: ((String, Int) -> Void)? = nil,
        onOpenFindBar: ((Bool) -> Void)? = nil,
        onFindNext: (() -> Void)? = nil,
        onFindPrevious: (() -> Void)? = nil,
        onUseSelectionForFind: (() -> Void)? = nil,
        registerTextFlushHandler: ((@escaping () -> Void) -> Void)? = nil
    ) {
        self._text = text
        self._cursorLine = cursorLine
        self._jumpToLineRequest = jumpToLineRequest
        self._pendingInsertion = pendingInsertion
        self._pendingReplacement = pendingReplacement
        self._pendingFocusRange = pendingFocusRange
        self.diagnostics = diagnostics
        self.fontSize = fontSize
        self.fontName = fontName
        self.customFonts = customFonts
        self.bibEntries = bibEntries
        self.spellingIssues = spellingIssues
        self.spellCheckEnabled = spellCheckEnabled
        self.activeSpellingIssueRange = activeSpellingIssueRange
        self.findMatches = findMatches
        self.activeFindMatchIndex = activeFindMatchIndex
        let resolvedTheme = editorTheme ?? (lightBackground ? .studioLight : .studioDark)
        self.editorTheme = resolvedTheme
        self.lightBackground = resolvedTheme.isLight
        self.onDropImageFile = onDropImageFile
        self.onPasteImage = onPasteImage
        self.onDropFontFiles = onDropFontFiles
        self.onDropBibFile = onDropBibFile
        self.onApplySpellingFix = onApplySpellingFix
        self.onReplaceAllSpellingWord = onReplaceAllSpellingWord
        self.onIgnoreSpellingWord = onIgnoreSpellingWord
        self.onLearnSpellingWord = onLearnSpellingWord
        self.onSelectionContextChange = onSelectionContextChange
        self.onOpenFindBar = onOpenFindBar
        self.onFindNext = onFindNext
        self.onFindPrevious = onFindPrevious
        self.onUseSelectionForFind = onUseSelectionForFind
        self.registerTextFlushHandler = registerTextFlushHandler
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    private func applyTheme(to scrollView: NSScrollView, textView: LaTeXEditorTextView, gutter: LineNumberGutterView?) {
        let palette = EditorColorPalette.palette(for: editorTheme)
        scrollView.appearance = NSAppearance(named: palette.isLight ? .aqua : .darkAqua)
        scrollView.drawsBackground = true
        scrollView.backgroundColor = palette.editorBackground

        textView.editorTheme = editorTheme
        textView.lightBackground = palette.isLight
        textView.drawsBackground = true
        textView.backgroundColor = palette.editorBackground
        textView.insertionPointColor = palette.insertionPoint
        textView.selectedTextAttributes = [
            .backgroundColor: palette.selectionBackground
        ]
        gutter?.editorTheme = editorTheme
        gutter?.lightBackground = palette.isLight
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(containerSize: NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = LaTeXEditorTextView(frame: .zero, textContainer: textContainer)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.allowsUndo = true
        textView.usesFindBar = false
        textView.textContainerInset = NSSize(width: 8, height: 10)
        textView.delegate = context.coordinator
        textView.onDropImageFile = onDropImageFile
        textView.onPasteImage = onPasteImage
        textView.onDropFontFiles = onDropFontFiles
        textView.onDropBibFile = onDropBibFile
        textView.onApplySpellingFix = onApplySpellingFix
        textView.onReplaceAllSpellingWord = onReplaceAllSpellingWord
        textView.onIgnoreSpellingWord = onIgnoreSpellingWord
        textView.onLearnSpellingWord = onLearnSpellingWord
        textView.onOpenFindBar = onOpenFindBar
        textView.onFindNext = onFindNext
        textView.onFindPrevious = onFindPrevious
        textView.onUseSelectionForFind = onUseSelectionForFind
        textView.editorFontSize = fontSize
        textView.editorFontName = fontName

        scrollView.documentView = textView

        let gutter = LineNumberGutterView(textView: textView)
        scrollView.verticalRulerView = gutter
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        context.coordinator.textView = textView
        context.coordinator.gutterView = gutter
        context.coordinator.lastFontSize = fontSize
        context.coordinator.lastFontName = fontName
        context.coordinator.lastEditorTheme = editorTheme
        let coordinator = context.coordinator
        textView.onFlushPendingEdits = { [weak coordinator] in
            coordinator?.flushPendingTextToBindingIfNeeded()
        }
        registerTextFlushHandler? { [weak coordinator] in
            coordinator?.flushPendingTextToBindingIfNeeded()
        }

        applyTheme(to: scrollView, textView: textView, gutter: gutter)

        textView.string = text
        context.coordinator.refreshCachedLineStartOffsets(for: text as NSString)
        LaTeXSyntaxHighlighter.shared.highlight(
            textStorage: textStorage,
            fontSize: fontSize,
            fontName: fontName,
            theme: editorTheme,
            lightBackground: editorTheme.isLight
        )
        context.coordinator.updateDiagnostics(diagnostics)

        // Observe scroll notifications to redraw line numbers and hide popup on scroll
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.boundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        scrollView.contentView.postsBoundsChangedNotifications = true

        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView,
              let textStorage = textView.textStorage
        else { return }

        textView.onDropImageFile = onDropImageFile
        textView.onPasteImage = onPasteImage
        textView.onDropFontFiles = onDropFontFiles
        textView.onDropBibFile = onDropBibFile
        textView.onApplySpellingFix = onApplySpellingFix
        textView.onReplaceAllSpellingWord = onReplaceAllSpellingWord
        textView.onIgnoreSpellingWord = onIgnoreSpellingWord
        textView.onLearnSpellingWord = onLearnSpellingWord
        textView.onOpenFindBar = onOpenFindBar
        textView.onFindNext = onFindNext
        textView.onFindPrevious = onFindPrevious
        textView.onUseSelectionForFind = onUseSelectionForFind
        let coordinatorRef = context.coordinator
        registerTextFlushHandler? { [weak coordinatorRef] in
            coordinatorRef?.flushPendingTextToBindingIfNeeded()
        }

        if let repRequest = pendingReplacement,
           context.coordinator.lastHandledReplacementID != repRequest.id {
            context.coordinator.flushPendingTextToBindingIfNeeded()
            context.coordinator.lastHandledReplacementID = repRequest.id
            context.coordinator.applyUndoableReplacement(repRequest, expectedFinalText: text)
            DispatchQueue.main.async {
                self.pendingReplacement = nil
            }
        }

        let themeOrFontChanged = (context.coordinator.lastEditorTheme != editorTheme) ||
                                 (context.coordinator.lastFontSize != fontSize) ||
                                 (context.coordinator.lastFontName != fontName)

        if themeOrFontChanged {
            context.coordinator.lastEditorTheme = editorTheme
            context.coordinator.lastFontSize = fontSize
            context.coordinator.lastFontName = fontName
            textView.editorFontSize = fontSize
            textView.editorFontName = fontName
            applyTheme(to: scrollView, textView: textView, gutter: context.coordinator.gutterView)
        }

        if (textView.string != text && !context.coordinator.isEditingText && !context.coordinator.hasUnflushedEditorText) || themeOrFontChanged {
            let oldText = textView.string
            let selectedRanges = textView.selectedRanges
            let adjustedRanges: [NSValue]
            if oldText != text {
                let oldNS = oldText as NSString
                let newNS = text as NSString
                let delta = newNS.length - oldNS.length
                let commonPrefixLen = (oldText.commonPrefix(with: text) as NSString).length
                adjustedRanges = selectedRanges.map { value in
                    let r = value.rangeValue
                    if delta != 0,
                       r.location >= commonPrefixLen,
                       r.location + r.length <= oldNS.length,
                       r.location + delta >= 0,
                       r.location + r.length + delta <= newNS.length {
                        let oldSuffix = oldNS.substring(from: r.location)
                        let newSuffix = newNS.substring(from: r.location + delta)
                        if oldSuffix == newSuffix {
                            return NSValue(range: NSRange(location: r.location + delta, length: r.length))
                        }
                    }
                    let clampedLoc = min(max(0, r.location), newNS.length)
                    let clampedLen = min(r.length, newNS.length - clampedLoc)
                    return NSValue(range: NSRange(location: clampedLoc, length: clampedLen))
                }
                textView.string = text
                textView.pendingEditedRange = nil
            } else {
                adjustedRanges = selectedRanges
            }
            context.coordinator.refreshCachedLineStartOffsets(for: text as NSString)
            context.coordinator.invalidateOverlayCache()
            LaTeXSyntaxHighlighter.shared.highlight(
                textStorage: textStorage,
                fontSize: fontSize,
                fontName: fontName,
                theme: editorTheme,
                lightBackground: editorTheme.isLight
            )
            textView.selectedRanges = adjustedRanges
            textView.needsDisplay = true
            context.coordinator.gutterView?.needsDisplay = true
        }

        context.coordinator.updateEditorTemporaryOverlays(
            issues: spellCheckEnabled ? spellingIssues : [],
            activeSpellingRange: activeSpellingIssueRange,
            findMatches: findMatches,
            activeFindIndex: activeFindMatchIndex,
            isLightTheme: editorTheme.isLight
        )
        context.coordinator.updateDiagnostics(diagnostics)

        if let focusReq = pendingFocusRange,
           context.coordinator.lastHandledFocusRangeID != focusReq.id {
            context.coordinator.lastHandledFocusRangeID = focusReq.id
            DispatchQueue.main.async {
                context.coordinator.focusCharacterRange(focusReq)
                self.pendingFocusRange = nil
            }
        }

        if let request = pendingInsertion, context.coordinator.lastHandledInsertionID != request.id {
            context.coordinator.lastHandledInsertionID = request.id
            DispatchQueue.main.async {
                context.coordinator.performCaretInsertion(request)
                self.pendingInsertion = nil
            }
        }

        if let targetLine = jumpToLineRequest {
            DispatchQueue.main.async {
                context.coordinator.scrollToLine(targetLine)
                self.jumpToLineRequest = nil
            }
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LaTeXCodeEditorView
        weak var textView: LaTeXEditorTextView?
        weak var gutterView: LineNumberGutterView?
        var isEditingText = false
        var lastFontSize: CGFloat = 13.5
        var lastFontName: String = ""
        var lastEditorTheme: EditorTheme = .studioLight
        var lastHandledInsertionID: UUID?
        var lastHandledReplacementID: UUID?
        var lastHandledFocusRangeID: UUID?

        var hasUnflushedEditorText = false
        private var pendingTextFlushWorkItem: DispatchWorkItem?

        var cachedLineStartOffsets: [Int] = [0]
        private var lastReportedCursorLine: Int = -1
        private var lastReportedSelectionLoc: Int = -1
        private var lastReportedSelectionLen: Int = -1

        private var hasAppliedOverlayState = false
        private var lastAppliedIssues: [SpellingIssue] = []
        private var lastActiveSpellingRange: NSRange?
        private var lastAppliedFindMatches: [EditorFindMatch] = []
        private var lastActiveFindIndex: Int?
        private var lastOverlayIsLight: Bool = true
        private var hasAppliedDiagnostics = false
        private var lastAppliedDiagnostics: [LaTeXDiagnostic] = []

        let popupController = AutoCompletePopupController()
        var activeQuery: CompletionQueryContext?

        func refreshCachedLineStartOffsets(for nsString: NSString) {
            let offsets = LineNumberGutterView.computeLineStartOffsets(for: nsString)
            cachedLineStartOffsets = offsets
            gutterView?.lineStartOffsets = offsets
        }

        func invalidateOverlayCache() {
            hasAppliedOverlayState = false
        }

        public func flushPendingTextToBindingIfNeeded() {
            pendingTextFlushWorkItem?.cancel()
            pendingTextFlushWorkItem = nil
            guard hasUnflushedEditorText, let textView = textView else { return }
            hasUnflushedEditorText = false
            let wasEditing = isEditingText
            isEditingText = true
            let latest = textView.string
            if parent.text != latest {
                parent.text = latest
            }
            isEditingText = wasEditing
        }

        private func scheduleCoalescedTextFlush() {
            hasUnflushedEditorText = true
            pendingTextFlushWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.flushPendingTextToBindingIfNeeded()
            }
            pendingTextFlushWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(65), execute: work)
        }

        public func textDidEndEditing(_ notification: Notification) {
            flushPendingTextToBindingIfNeeded()
        }

        override init() {
            fatalError("Use init(_:)")
        }

        init(_ parent: LaTeXCodeEditorView) {
            self.parent = parent
            super.init()
            popupController.onAcceptItem = { [weak self] item in
                self?.acceptCompletion(item)
            }
        }

        @objc func boundsDidChange(_ notification: Notification) {
            gutterView?.needsDisplay = true
            popupController.hide()
        }

        public func textDidChange(_ notification: Notification) {
            guard let textView = textView, let textStorage = textView.textStorage else { return }
            isEditingText = true
            let editedRange = textView.pendingEditedRange ?? textView.selectedRange()
            let replacedLen = textView.pendingReplacedLength
            let insertedLen = textView.pendingInsertedLength
            let touchedNewline = textView.pendingEditTouchedNewline
            textView.pendingEditedRange = nil
            textView.pendingReplacedLength = 0
            textView.pendingInsertedLength = 0
            textView.pendingEditTouchedNewline = false

            let previousLineCount = cachedLineStartOffsets.count
            LineNumberGutterView.applyIncrementalEdit(
                to: &cachedLineStartOffsets,
                editLocation: editedRange.location,
                replacedLength: replacedLen,
                insertedLength: insertedLen,
                mightAffectNewlines: touchedNewline,
                nsString: textStorage.mutableString
            )
            gutterView?.lineStartOffsets = cachedLineStartOffsets

            LaTeXSyntaxHighlighter.shared.highlight(
                textStorage: textStorage,
                fontSize: parent.fontSize,
                fontName: parent.fontName,
                theme: parent.editorTheme,
                lightBackground: parent.editorTheme.isLight,
                targetRange: editedRange
            )
            scheduleCoalescedTextFlush()
            updateCursorLine()
            refreshAutoComplete()
            textView.invalidateActiveLineHighlight()
            if cachedLineStartOffsets.count != previousLineCount {
                gutterView?.needsDisplay = true
            }
            isEditingText = false
        }

        public func textViewDidChangeSelection(_ notification: Notification) {
            updateCursorLine()
            textView?.invalidateActiveLineHighlight()
            if !isEditingText {
                // Hide autocomplete when user clicks elsewhere or moves cursor outside active token
                refreshAutoComplete(onlyUpdateIfAlreadyVisible: true)
            }
        }

        public func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if popupController.isVisible {
                if commandSelector == #selector(NSResponder.moveDown(_:)) {
                    popupController.moveSelection(delta: 1)
                    updateGhostText()
                    return true
                }
                if commandSelector == #selector(NSResponder.moveUp(_:)) {
                    popupController.moveSelection(delta: -1)
                    updateGhostText()
                    return true
                }
                if commandSelector == #selector(NSResponder.insertTab(_:)) ||
                   commandSelector == #selector(NSResponder.insertNewline(_:)) {
                    if let selected = popupController.selectedItem {
                        acceptCompletion(selected)
                        return true
                    }
                }
                if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                    dismissAutoComplete()
                    return true
                }
            } else {
                // Allow manual trigger with Escape / Option+Escape
                if commandSelector == #selector(NSResponder.complete(_:)) ||
                   commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                    refreshAutoComplete(onlyUpdateIfAlreadyVisible: false)
                    if popupController.isVisible {
                        return true
                    }
                }
            }
            return false
        }

        private func refreshAutoComplete(onlyUpdateIfAlreadyVisible: Bool = false) {
            guard let textView = textView, let textStorage = textView.textStorage else { return }
            let sel = textView.selectedRange()
            guard sel.length == 0 else {
                dismissAutoComplete()
                return
            }

            guard let query = LaTeXAutoCompleteEngine.extractQuery(
                inNSString: textStorage.mutableString,
                cursorLocation: sel.location
            ) else {
                dismissAutoComplete()
                return
            }

            if onlyUpdateIfAlreadyVisible && !popupController.isVisible {
                return
            }

            let suggestions = LaTeXAutoCompleteEngine.suggestions(
                for: query,
                in: textView.string,
                customFonts: parent.customFonts,
                bibEntries: parent.bibEntries
            )
            guard !suggestions.isEmpty else {
                dismissAutoComplete()
                return
            }

            self.activeQuery = query
            let caretScreenPoint = screenPointForCharacter(at: query.replacementRange.location, in: textView)
            popupController.show(items: suggestions, at: caretScreenPoint, parentWindow: textView.window)
            updateGhostText()
        }

        private func updateGhostText() {
            guard let textView = textView,
                  let query = activeQuery,
                  let selected = popupController.selectedItem
            else {
                textView?.ghostSuffix = ""
                return
            }
            let plain = selected.plainInsertion.text
            if plain.lowercased().hasPrefix(query.prefix.lowercased()) {
                let suffix = String(plain.dropFirst(query.prefix.count))
                textView.ghostSuffix = suffix
            } else {
                textView.ghostSuffix = ""
            }
        }

        private func dismissAutoComplete() {
            activeQuery = nil
            textView?.ghostSuffix = ""
            popupController.hide()
        }

        public func acceptCompletion(_ item: LaTeXCompletionItem) {
            guard let textView = textView,
                  let textStorage = textView.textStorage,
                  let query = activeQuery
            else { return }

            let nsString = textView.string as NSString
            guard NSMaxRange(query.replacementRange) <= nsString.length else {
                dismissAutoComplete()
                return
            }

            // Preserve leading indentation of the current line for multi-line expansions (like \begin{align}...\end{align})
            let lineRange = nsString.lineRange(for: NSRange(location: query.replacementRange.location, length: 0))
            let lineText = nsString.substring(with: lineRange)
            let leadingIndent = String(lineText.prefix { $0 == " " || $0 == "\t" })

            let rawLines = item.insertText.components(separatedBy: "\n")
            let indentedInsert: String
            if rawLines.count > 1 && !leadingIndent.isEmpty {
                indentedInsert = ([rawLines[0]] + rawLines.dropFirst().map { leadingIndent + $0 }).joined(separator: "\n")
            } else {
                indentedInsert = item.insertText
            }

            let (cleanText, cursorOffset) = LaTeXCompletionItem(
                trigger: item.trigger,
                category: item.category,
                detail: item.detail,
                insertText: indentedInsert
            ).plainInsertion

            dismissAutoComplete()

            if textView.shouldChangeText(in: query.replacementRange, replacementString: cleanText) {
                pendingTextFlushWorkItem?.cancel()
                pendingTextFlushWorkItem = nil
                hasUnflushedEditorText = false
                isEditingText = true
                textStorage.replaceCharacters(in: query.replacementRange, with: cleanText)
                textView.didChangeText()
                textView.pendingEditedRange = nil

                let newCursorLocation = query.replacementRange.location + cursorOffset
                textView.setSelectedRange(NSRange(location: newCursorLocation, length: 0))

                let updatedText = textView.string
                refreshCachedLineStartOffsets(for: updatedText as NSString)
                let highlightSpan = NSRange(location: query.replacementRange.location, length: (cleanText as NSString).length)
                LaTeXSyntaxHighlighter.shared.highlight(
                    textStorage: textStorage,
                    fontSize: parent.fontSize,
                    fontName: parent.fontName,
                    theme: parent.editorTheme,
                    lightBackground: parent.editorTheme.isLight,
                    targetRange: highlightSpan
                )
                parent.text = updatedText
                updateCursorLine()
                textView.invalidateActiveLineHighlight()
                gutterView?.needsDisplay = true
                isEditingText = false
            }
        }

        private func screenPointForCharacter(at charIndex: Int, in textView: NSTextView) -> NSPoint {
            guard let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer,
                  let window = textView.window
            else { return .zero }

            let safeIdx = max(0, min(charIndex, (textView.string as NSString).length))
            let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: safeIdx, length: 0), actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += textView.textContainerInset.width
            rect.origin.y += textView.textContainerInset.height

            let viewPoint = NSPoint(x: rect.minX, y: rect.maxY)
            let windowPoint = textView.convert(viewPoint, to: nil)
            return window.convertPoint(toScreen: windowPoint)
        }

        private func updateCursorLine() {
            guard let textView = textView, let textStorage = textView.textStorage else { return }
            let selectedRange = textView.selectedRange()
            let nsString: NSString = textStorage.mutableString
            let safeLoc = min(selectedRange.location, nsString.length)
            let safeLen = min(selectedRange.length, max(0, nsString.length - safeLoc))

            let line = LineNumberGutterView.lineNumber(forUTF16Offset: safeLoc, in: cachedLineStartOffsets)
            gutterView?.currentCursorLine = line

            let lineChanged = (line != lastReportedCursorLine)
            let selectionChanged = (safeLoc != lastReportedSelectionLoc) || (safeLen != lastReportedSelectionLen)
            guard lineChanged || selectionChanged else { return }

            lastReportedCursorLine = line
            lastReportedSelectionLoc = safeLoc
            lastReportedSelectionLen = safeLen

            let selectedSubstring = safeLen > 0
                ? nsString.substring(with: NSRange(location: safeLoc, length: safeLen))
                : ""
            let callback = parent.onSelectionContextChange
            DispatchQueue.main.async {
                if lineChanged, self.parent.cursorLine != line {
                    self.parent.cursorLine = line
                }
                if selectionChanged {
                    callback?(selectedSubstring, safeLoc)
                }
            }
        }

        func applyUndoableReplacement(_ request: EditorReplacementRequest, expectedFinalText: String) {
            pendingTextFlushWorkItem?.cancel()
            pendingTextFlushWorkItem = nil
            hasUnflushedEditorText = false
            guard let textView = textView,
                  let textStorage = textView.textStorage else { return }
            guard textView.string != expectedFinalText, !request.items.isEmpty else { return }

            let currentLength = (textView.string as NSString).length
            let allValid = request.items.allSatisfy {
                $0.nsRange.location >= 0 && NSMaxRange($0.nsRange) <= currentLength
            }
            guard allValid else { return }

            isEditingText = true
            textView.undoManager?.beginUndoGrouping()
            for item in request.items.reversed() {
                if textView.shouldChangeText(in: item.nsRange, replacementString: item.replacementText) {
                    textStorage.replaceCharacters(in: item.nsRange, with: item.replacementText)
                }
            }
            textView.didChangeText()
            textView.undoManager?.endUndoGrouping()
            let affectedSpan = textView.pendingEditedRange
            textView.pendingEditedRange = nil

            refreshCachedLineStartOffsets(for: textView.string as NSString)
            invalidateOverlayCache()
            LaTeXSyntaxHighlighter.shared.highlight(
                textStorage: textStorage,
                fontSize: parent.fontSize,
                fontName: parent.fontName,
                theme: parent.editorTheme,
                lightBackground: parent.editorTheme.isLight,
                targetRange: request.items.count == 1 ? affectedSpan : nil
            )

            let updatedLength = (textView.string as NSString).length
            if let selectAfter = request.selectAfterRange,
               selectAfter.location >= 0,
               NSMaxRange(selectAfter) <= updatedLength {
                textView.setSelectedRange(selectAfter)
                textView.scrollRangeToVisible(selectAfter)
            }
            updateCursorLine()
            textView.invalidateActiveLineHighlight()
            gutterView?.needsDisplay = true
            isEditingText = false
        }

        func focusCharacterRange(_ request: EditorFocusRangeRequest) {
            guard let textView = textView else { return }
            let length = (textView.string as NSString).length
            guard request.nsRange.location >= 0,
                  NSMaxRange(request.nsRange) <= length else { return }
            if request.makeEditorFirstResponder {
                textView.window?.makeFirstResponder(textView)
            }
            textView.setSelectedRange(request.nsRange)
            textView.scrollRangeToVisible(request.nsRange)
            if request.showFindPulse {
                textView.showFindIndicator(for: request.nsRange)
            }
            updateCursorLine()
        }

        func updateEditorTemporaryOverlays(
            issues: [SpellingIssue],
            activeSpellingRange: NSRange?,
            findMatches: [EditorFindMatch],
            activeFindIndex: Int?,
            isLightTheme: Bool
        ) {
            guard let textView = textView,
                  let layoutManager = textView.layoutManager else { return }

            if hasAppliedOverlayState,
               issues == lastAppliedIssues,
               activeSpellingRange == lastActiveSpellingRange,
               findMatches == lastAppliedFindMatches,
               activeFindIndex == lastActiveFindIndex,
               isLightTheme == lastOverlayIsLight {
                return
            }

            hasAppliedOverlayState = true
            lastAppliedIssues = issues
            lastActiveSpellingRange = activeSpellingRange
            lastAppliedFindMatches = findMatches
            lastActiveFindIndex = activeFindIndex
            lastOverlayIsLight = isLightTheme

            let length = (textView.string as NSString).length
            let fullRange = NSRange(location: 0, length: length)
            if length > 0 {
                layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: fullRange)
                layoutManager.removeTemporaryAttribute(.underlineColor, forCharacterRange: fullRange)
                layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)
            }
            textView.activeSpellingIssues = issues
            let underlineVal = NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue
            for issue in issues {
                guard issue.nsRange.location >= 0,
                      NSMaxRange(issue.nsRange) <= length else { continue }
                layoutManager.addTemporaryAttributes([
                    .underlineStyle: underlineVal,
                    .underlineColor: NSColor.systemRed
                ], forCharacterRange: issue.nsRange)
            }

            if let spellRange = activeSpellingRange,
               spellRange.location >= 0,
               NSMaxRange(spellRange) <= length {
                layoutManager.addTemporaryAttribute(
                    .backgroundColor,
                    value: NSColor.systemRed.withAlphaComponent(isLightTheme ? 0.16 : 0.28),
                    forCharacterRange: spellRange
                )
            }

            if !findMatches.isEmpty {
                let passiveColor = NSColor.systemYellow.withAlphaComponent(isLightTheme ? 0.28 : 0.24)
                let activeColor = NSColor.systemOrange.withAlphaComponent(isLightTheme ? 0.48 : 0.52)
                for (idx, match) in findMatches.enumerated() {
                    guard match.nsRange.location >= 0,
                          NSMaxRange(match.nsRange) <= length else { continue }
                    layoutManager.addTemporaryAttribute(
                        .backgroundColor,
                        value: (idx == activeFindIndex) ? activeColor : passiveColor,
                        forCharacterRange: match.nsRange
                    )
                }
            }
        }

        func performCaretInsertion(_ request: EditorInsertionRequest) {
            flushPendingTextToBindingIfNeeded()
            guard let textView = textView,
                  let textStorage = textView.textStorage else { return }
            let sel = textView.selectedRange()
            let length = (textView.string as NSString).length
            let safeRange = NSRange(
                location: min(sel.location, length),
                length: min(sel.length, max(0, length - min(sel.location, length)))
            )
            if textView.shouldChangeText(in: safeRange, replacementString: request.text) {
                isEditingText = true
                textStorage.replaceCharacters(in: safeRange, with: request.text)
                textView.didChangeText()
                textView.pendingEditedRange = nil

                let insertedLength = (request.text as NSString).length
                let newLength = (textView.string as NSString).length
                let targetCaret = max(0, min(newLength, safeRange.location + insertedLength - request.cursorBacktrackOffset))
                textView.setSelectedRange(NSRange(location: targetCaret, length: 0))

                let updatedText = textView.string
                refreshCachedLineStartOffsets(for: updatedText as NSString)
                let highlightSpan = NSRange(location: safeRange.location, length: insertedLength)
                LaTeXSyntaxHighlighter.shared.highlight(
                    textStorage: textStorage,
                    fontSize: parent.fontSize,
                    fontName: parent.fontName,
                    theme: parent.editorTheme,
                    lightBackground: parent.editorTheme.isLight,
                    targetRange: highlightSpan
                )
                parent.text = updatedText
                updateCursorLine()
                textView.scrollRangeToVisible(NSRange(location: targetCaret, length: 0))
                textView.invalidateActiveLineHighlight()
                gutterView?.needsDisplay = true
                isEditingText = false
            }
        }

        func updateDiagnostics(_ diagnostics: [LaTeXDiagnostic]) {
            if hasAppliedDiagnostics && diagnostics == lastAppliedDiagnostics {
                return
            }
            hasAppliedDiagnostics = true
            lastAppliedDiagnostics = diagnostics

            var map: [Int: DiagnosticSeverity] = [:]
            for diag in diagnostics {
                guard let line = diag.line else { continue }
                if let existing = map[line] {
                    if existing != .error && diag.severity == .error {
                        map[line] = .error
                    }
                } else {
                    map[line] = diag.severity
                }
            }
            gutterView?.diagnosticsByLine = map
        }

        func scrollToLine(_ targetLine: Int) {
            guard let textView = textView else { return }
            let nsString = textView.string as NSString
            var currentLine = 1
            var index = 0
            while index < nsString.length && currentLine < targetLine {
                let lineRange = nsString.lineRange(for: NSRange(location: index, length: 0))
                index = NSMaxRange(lineRange)
                currentLine += 1
            }
            let targetRange = nsString.lineRange(for: NSRange(location: min(index, max(0, nsString.length - 1)), length: 0))
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRange(targetRange)
            textView.scrollRangeToVisible(targetRange)
            textView.showFindIndicator(for: targetRange)
            updateCursorLine()
        }
    }
}
