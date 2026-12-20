import AppKit
import Foundation
import PDFKit
import SwiftUI
import Testing
@testable import LaTeXaP

struct LaTeXaPTests {
    @Test func outlineParserDetectsSectionsAndExpl3Macros() {
        let sample = #"""
        \documentclass{article}
        \ExplSyntaxOn
        \NewDocumentCommand{\ExpandFactorial}{ m } { #1 }
        \cs_new:Npn \latexap_factorial:n #1 { #1 }
        \NewDocumentEnvironment{CalloutBox}{ m } { } { }
        \ExplSyntaxOff
        \begin{document}
        \section{Introduction}
        \subsection{Details}
        \end{document}
        """#

        let items = OutlineParser.parse(source: sample)
        #expect(items.count == 5)
        #expect(items[0].badge == "xparse")
        #expect(items[0].title == "\\ExpandFactorial")
        #expect(items[1].badge == "expl3")
        #expect(items[1].title == "\\latexap_factorial:n")
        #expect(items[2].badge == "env")
        #expect(items[3].title == "Introduction")
        #expect(items[4].title == "Details")
    }

    @Test func diagnosticParserExtractsLineAndErrors() {
        let stderr = """
        error: document.tex:14: Undefined control sequence.
        warning: document.tex:22: Overfull \\hbox (12.0pt too wide)
        """
        let logFile = """
        ! LaTeX cmd Error: First argument of '\\NewDocumentCommand' must be a command.
        l.14   }
        LaTeX Warning: Reference `eq:missing' on page 1 undefined on input line 42.
        """

        let diags = TectonicService.parseDiagnostics(stderr: stderr, stdout: "", logFile: logFile)
        #expect(diags.contains(where: { $0.severity == .error && $0.line == 14 }))
        #expect(diags.contains(where: { $0.severity == .warning && $0.line == 42 }))
    }

    @Test func syncTeXParserAndBidirectionalLookup() {
        let sampleSyncTeX = """
        SyncTeX Version:1
        Input:1:/tmp/document.tex
        Output:pdf
        Magnification:1000
        Unit:1
        X Offset:0
        Y Offset:0
        Content:
        {1
        h1,25:4736287,9061663:23592960,785929,244045
        (1,40:7750943,19938693:13592960,785929,244045
        )
        }
        """
        let data = SyncTeXParser.parse(text: sampleSyncTeX)
        #expect(data.inputs[1] == "/tmp/document.tex")
        #expect(data.boxes.count == 2)

        let forward = data.forwardSearch(line: 25)
        #expect(forward != nil)
        #expect(forward?.page == 1)
        #expect(forward?.line == 25)

        if let box40 = data.forwardSearch(line: 40) {
            let backwardLine = data.backwardSearch(page: 1, xPt: box40.xPt + 10, yTopPt: box40.yTopPt)
            #expect(backwardLine == 40)
        } else {
            Issue.record("Expected forward box for line 40")
        }
    }

    @Test func tectonicEndToEndLaTeX3Compilation() async {
        let service = TectonicService()
        for template in LaTeXCatalog.templates {
            let result = await service.compile(source: template.content)
            #expect(result.success, "Expected template '\(template.id)' to compile cleanly. Log: \(result.logOutput)")
            #expect(result.pdfURL != nil)
        }
    }

    @Test func autoCompleteSuggestsExpl3AndUserMacros() {
        let doc = #"""
        \documentclass{article}
        \ExplSyntaxOn
        \NewDocumentCommand{\MyCustomMacro}{ m m } { #1 #2 }
        \tl_new:N \l_custom_token_tl
        \ExplSyntaxOff
        \begin{document}
        \MyCu
        """#

        let cursorAtEnd = (doc as NSString).length
        let query = LaTeXAutoCompleteEngine.extractQuery(in: doc, cursorLocation: cursorAtEnd)
        #expect(query != nil)
        #expect(query?.prefix == "\\MyCu")

        if let query = query {
            let results = LaTeXAutoCompleteEngine.suggestions(for: query, in: doc)
            #expect(results.first?.trigger == "\\MyCustomMacro")
            #expect(results.first?.category == "user")
            #expect(results.first?.plainInsertion.text == "\\MyCustomMacro{}{}")
        }

        // Test \begin{ali environment auto-expansion
        let envSource = "\\begin{ali"
        let envQuery = LaTeXAutoCompleteEngine.extractQuery(in: envSource, cursorLocation: (envSource as NSString).length)
        #expect(envQuery?.enclosingCommand == "begin")
        if let envQuery = envQuery {
            let envSuggestions = LaTeXAutoCompleteEngine.suggestions(for: envQuery, in: envSource)
            #expect(envSuggestions.contains(where: { $0.trigger == "\\begin{align}" && $0.plainInsertion.text.contains("\\end{align}") }))
        }
    }

    @Test func contextSuggestionsAndPythonPackages() {
        // 1. Empty document shows Getting Started suggestions
        let emptyAnalysis = ContextSuggestionsEngine.analyze(source: "   \n ", cursorLine: 1, diagnostics: [])
        #expect(emptyAnalysis.contextBadge.contains("Empty Document"))
        #expect(emptyAnalysis.items.count >= 3)
        #expect(emptyAnalysis.items.first?.snippetToInsert?.contains("\\documentclass") == true)

        // 2. Inside \ExplSyntaxOn shows expl3 guidance
        let expl3Doc = """
        \\documentclass{article}
        \\ExplSyntaxOn
        \\tl_new:N \\l_my_tl
        """
        let expl3Analysis = ContextSuggestionsEngine.analyze(source: expl3Doc, cursorLine: 3, diagnostics: [])
        #expect(expl3Analysis.contextBadge.contains("ExplSyntaxOn"))
        #expect(expl3Analysis.items.contains(where: { $0.category == "expl3 Guide" }))

        // 3. Python packages are available in the catalog
        let pythonPackages = LaTeXCatalog.commonPackages.filter { $0.category == "Python & Code" }
        #expect(pythonPackages.contains(where: { $0.package == "pythonhighlight" }))
        #expect(pythonPackages.contains(where: { $0.package == "pythontex" }))
        #expect(pythonPackages.contains(where: { $0.package == "minted" }))
        #expect(pythonPackages.contains(where: { $0.package == "listings" }))
    }

    @Test func bibliographyAndCrossRefAutoComplete() {
        let doc = #"""
        \documentclass{article}
        \begin{document}
        \section{Intro}\label{sec:intro}
        \begin{equation}\label{eq:euler}
          e^{i\pi} + 1 = 0
        \end{equation}
        See \ref{eq:
        \begin{thebibliography}{9}
        \bibitem{nesterov1983}
        Y. Nesterov, ``Accelerated method,'' 1983.
        \end{thebibliography}
        \end{document}
        """#

        let entries = BibliographyService.extractEntries(fromSource: doc)
        #expect(entries.count == 1)
        #expect(entries.first?.key == "nesterov1983")
        #expect(entries.first?.year == "1983")

        let labels = BibliographyService.extractLabels(from: doc)
        #expect(labels.count == 2)
        #expect(labels.contains(where: { $0.label == "sec:intro" }))
        #expect(labels.contains(where: { $0.label == "eq:euler" }))

        // Test \cite{nes autocomplete
        let citeDoc = doc + "\n\\cite{nes"
        if let citeQuery = LaTeXAutoCompleteEngine.extractQuery(in: citeDoc, cursorLocation: (citeDoc as NSString).length) {
            #expect(citeQuery.enclosingCommand == "cite")
            let suggestions = LaTeXAutoCompleteEngine.suggestions(for: citeQuery, in: citeDoc)
            #expect(suggestions.first?.trigger == "nesterov1983")
            #expect(suggestions.first?.category == "bib")
        } else {
            Issue.record("Expected cite query")
        }

        // Test \eqref{eq: autocomplete
        let refDoc = doc + "\n\\eqref{eq:"
        if let refQuery = LaTeXAutoCompleteEngine.extractQuery(in: refDoc, cursorLocation: (refDoc as NSString).length) {
            #expect(refQuery.enclosingCommand == "ref")
            let suggestions = LaTeXAutoCompleteEngine.suggestions(for: refQuery, in: refDoc)
            #expect(suggestions.first?.trigger == "eq:euler")
            #expect(suggestions.first?.category == "ref")
        } else {
            Issue.record("Expected ref query")
        }
    }

    @Test func expl3LinterAndDocumentStatistics() {
        let badExpl3 = #"""
        \documentclass{article}
        \ExplSyntaxOn
        \tl_new:N \bad_var_name
        \cs_new:Npn \my_module_func:nn #1 { #1 }
        \ExplSyntaxOff
        \begin{document}
        Hello world from modern LaTeX3 document prose $x + y = z$.
        \end{document}
        """#

        let warnings = Expl3Linter.lint(source: badExpl3)
        #expect(warnings.count == 2)
        #expect(warnings.contains(where: { $0.line == 3 && $0.message.contains("\\bad_var_name") }))
        #expect(warnings.contains(where: { $0.line == 4 && $0.message.contains("declares 2 argument(s)") }))

        let stats = Expl3Linter.computeStatistics(source: badExpl3)
        #expect(stats.wordCount >= 7)
        #expect(stats.mathCount == 1)
        #expect(stats.expl3SymbolCount >= 2)
    }

    @Test func visualMatrixAndCSVToBooktabsGenerator() {
        let matrix = VisualToolsGenerator.generateMatrix(env: "bmatrix", rows: 2, cols: 2, fillIdentity: true)
        #expect(matrix.contains("\\begin{bmatrix}"))
        #expect(matrix.contains("1 & 0 \\\\"))
        #expect(matrix.contains("0 & 1"))

        let csv = "Optimizer, Rate\nGD, Linear\nNAG, Accelerated"
        let table = VisualToolsGenerator.convertCSVToBooktabs(csvText: csv, caption: "Results", label: "tab:res")
        #expect(table.contains("\\toprule"))
        #expect(table.contains("\\textbf{Optimizer} & \\textbf{Rate} \\\\"))
        #expect(table.contains("GD & Linear \\\\"))
        #expect(table.contains("\\bottomrule"))
    }

    @Test func updateCheckerVersionComparisonAndJSONParsing() {
        #expect(UpdateCheckerService.isVersion("0.1.2", newerThan: "0.1.1"))
        #expect(UpdateCheckerService.isVersion("v0.2", newerThan: "0.1.1"))
        #expect(!UpdateCheckerService.isVersion("0.1.1", newerThan: "0.1.1"))
        #expect(!UpdateCheckerService.isVersion("0.1.0", newerThan: "0.1.1"))

        let sampleReleaseJSON = """
        {
          "tag_name": "v0.2.0",
          "html_url": "https://github.com/jameslloyd/LaTeXaP/releases/tag/v0.2.0",
          "draft": false,
          "assets": [
            {
              "name": "LaTeXaP-macOS.zip",
              "browser_download_url": "https://github.com/jameslloyd/LaTeXaP/releases/download/v0.2.0/LaTeXaP-macOS.zip"
            }
          ]
        }
        """.data(using: .utf8)!

        let update = UpdateCheckerService.parseReleaseJSON(data: sampleReleaseJSON, currentVersion: "0.1.1")
        #expect(update != nil)
        #expect(update?.latestVersion == "0.2.0")
        #expect(update?.tagName == "v0.2.0")
        #expect(update?.downloadURL.absoluteString == "https://github.com/jameslloyd/LaTeXaP/releases/download/v0.2.0/LaTeXaP-macOS.zip")

        // Verify download URL security allowlist
        #expect(UpdateCheckerService.isAllowedDownloadURL(URL(string: "https://github.com/jameslloyd/LaTeXaP/releases/download/v0.3.3/LaTeXaP-macOS.zip")!))
        #expect(UpdateCheckerService.isAllowedDownloadURL(URL(string: "https://objects.githubusercontent.com/github-production-release-asset/123")!))
        #expect(!UpdateCheckerService.isAllowedDownloadURL(URL(string: "http://github.com/jameslloyd/LaTeXaP/releases/download/v0.3.3/LaTeXaP-macOS.zip")!))
        #expect(!UpdateCheckerService.isAllowedDownloadURL(URL(string: "https://evil.example.com/LaTeXaP-macOS.zip")!))

        let noUpdate = UpdateCheckerService.parseReleaseJSON(data: sampleReleaseJSON, currentVersion: "0.2.0")
        #expect(noUpdate == nil)

        let upToDateStatus = UpdateCheckerService.evaluateReleaseJSON(data: sampleReleaseJSON, currentVersion: "0.2.0")
        #expect(upToDateStatus == .upToDate(currentVersion: "0.2.0", latestTag: "v0.2.0"))

        let availableStatus = UpdateCheckerService.evaluateReleaseJSON(data: sampleReleaseJSON, currentVersion: "0.1.1")
        if case .updateAvailable(let found) = availableStatus {
            #expect(found.latestVersion == "0.2.0")
            #expect(found.tagName == "v0.2.0")
        } else {
            Issue.record("Expected updateAvailable status")
        }

        let draftJSON = """
        {
          "tag_name": "v0.3.0",
          "html_url": "https://github.com/jameslloyd/LaTeXaP/releases/tag/v0.3.0",
          "draft": true
        }
        """.data(using: .utf8)!
        #expect(UpdateCheckerService.evaluateReleaseJSON(data: draftJSON, currentVersion: "0.1.2") == .upToDate(currentVersion: "0.1.2", latestTag: nil))
    }

    @Test @MainActor func autoUpdateBundleExtractionSwapAndPersistence() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("LaTeXaPAutoUpdateTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPAutoUpdateSuite.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? fm.removeItem(at: tempRoot)
        }

        // 1. Verify autoUpdateEnabled persistence on DocumentViewModel
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        let vm1 = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        #expect(!vm1.autoUpdateEnabled)
        vm1.autoUpdateEnabled = true

        let vm2 = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        #expect(vm2.autoUpdateEnabled)

        // 2. Build a mock v0.3.4 LaTeXaP.app bundle, zip it with ditto, and test installUpdateFromZip
        let sourceBundleDir = tempRoot.appendingPathComponent("SourcePayload", isDirectory: true)
        let newApp = sourceBundleDir.appendingPathComponent("LaTeXaP.app", isDirectory: true)
        let newMacOS = newApp.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: newMacOS, withIntermediateDirectories: true)
        try "#!/bin/sh\necho v0.3.4".write(to: newMacOS.appendingPathComponent("LaTeXaP"), atomically: true, encoding: .utf8)
        try "<plist version=\"1.0\"><dict><key>CFBundleShortVersionString</key><string>0.3.4</string></dict></plist>"
            .write(to: newApp.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)

        let zipURL = tempRoot.appendingPathComponent("LaTeXaP-update.zip")
        let dittoZip = Process()
        dittoZip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        dittoZip.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", newApp.path, zipURL.path]
        try dittoZip.run()
        dittoZip.waitUntilExit()
        #expect(dittoZip.terminationStatus == 0)

        // Existing older target app bundle to be replaced
        let installDir = tempRoot.appendingPathComponent("Applications", isDirectory: true)
        let targetApp = installDir.appendingPathComponent("LaTeXaP.app", isDirectory: true)
        let oldMacOS = targetApp.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: oldMacOS, withIntermediateDirectories: true)
        try "OLD_BINARY".write(to: oldMacOS.appendingPathComponent("LaTeXaP"), atomically: true, encoding: .utf8)

        let installedURL = try UpdateCheckerService.installUpdateFromZip(
            zipURL: zipURL,
            targetAppURL: targetApp,
            relaunch: false
        )
        #expect(installedURL == targetApp.standardizedFileURL)
        let updatedPlist = try String(contentsOf: targetApp.appendingPathComponent("Contents/Info.plist"), encoding: .utf8)
        #expect(updatedPlist.contains("0.3.4"))
        let updatedBin = try String(contentsOf: targetApp.appendingPathComponent("Contents/MacOS/LaTeXaP"), encoding: .utf8)
        #expect(updatedBin.contains("v0.3.4"))

        // 3. Invalid zip without LaTeXaP.app throws invalidAppBundle
        let emptyDir = tempRoot.appendingPathComponent("EmptyPayload", isDirectory: true)
        try fm.createDirectory(at: emptyDir, withIntermediateDirectories: true)
        try "hello".write(to: emptyDir.appendingPathComponent("readme.txt"), atomically: true, encoding: .utf8)
        let badZipURL = tempRoot.appendingPathComponent("bad.zip")
        let badDitto = Process()
        badDitto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        badDitto.arguments = ["-c", "-k", emptyDir.path, badZipURL.path]
        try badDitto.run()
        badDitto.waitUntilExit()

        #expect(throws: UpdateInstallError.self) {
            _ = try UpdateCheckerService.installUpdateFromZip(
                zipURL: badZipURL,
                targetAppURL: targetApp,
                relaunch: false
            )
        }
    }

    // MARK: - Custom Fonts Tests

    private func sampleSystemFontURL() -> URL? {
        let candidates = [
            "/System/Library/Fonts/Geneva.ttf",
            "/System/Library/Fonts/Supplemental/Courier New.ttf",
            "/System/Library/Fonts/Courier.ttc",
            "/System/Library/Fonts/Helvetica.ttc"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    @Test func fontModelsAndCTANPresets() {
        #expect(FontFileFormat.from(url: URL(fileURLWithPath: "/tmp/MyFont.ttf")) == .ttf)
        #expect(FontFileFormat.from(url: URL(fileURLWithPath: "/tmp/MyFont.OTF")) == .otf)
        #expect(FontFileFormat.from(url: URL(fileURLWithPath: "/tmp/MyFont.ttc")) == .ttc)
        #expect(FontFileFormat.from(url: URL(fileURLWithPath: "/tmp/MyFont.woff2")) == nil)
        #expect(FontFileFormat.from(url: URL(fileURLWithPath: "/tmp/MyFont.svg")) == nil)

        #expect(LaTeXFontRole.main.latexCommand == "\\setmainfont")
        #expect(LaTeXFontRole.sans.latexCommand == "\\setsansfont")
        #expect(LaTeXFontRole.mono.latexCommand == "\\setmonofont")
        #expect(LaTeXFontRole.customFamily.latexCommand == "\\newfontfamily")

        let presetWithOpts = CTANFontPreset(
            id: "fira",
            name: "Fira",
            packageName: "fira",
            options: "sfdefault",
            classification: "Sans-Serif",
            description: "Fira"
        )
        #expect(presetWithOpts.usepackageStatement == "\\usepackage[sfdefault]{fira}")

        let pkgNames = Set(LaTeXCatalog.commonPackages.map(\.package))
        for expected in ["fontspec", "libertinus", "ebgaramond", "fira", "plex", "lmodern", "tgpagella"] {
            #expect(pkgNames.contains(expected), "Expected \(expected) in LaTeXCatalog.commonPackages")
        }
        #expect(LaTeXCatalog.ctanFontPresets.count >= 6)
    }

    @Test func fontLibraryValidationSanitizationAndManifestCRUD() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPFontTests-\(UUID().uuidString)", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        let stagingDir = tempRoot.appendingPathComponent("Staging", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let service = FontLibraryService(storageDirectory: storageDir)

        // 1. Missing file
        #expect(throws: FontImportError.self) {
            _ = try service.importFont(from: stagingDir.appendingPathComponent("Missing.ttf"))
        }

        // 2. Unsupported extension (.woff2)
        let woffURL = stagingDir.appendingPathComponent("WebFont.woff2")
        try Data([0x77, 0x4F, 0x46, 0x32]).write(to: woffURL)
        do {
            _ = try service.importFont(from: woffURL)
            Issue.record("Expected unsupportedFormat error")
        } catch let error as FontImportError {
            if case .unsupportedFormat(let ext) = error {
                #expect(ext == ".woff2")
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }

        // 3. Corrupt font bytes with .ttf extension
        let corruptURL = stagingDir.appendingPathComponent("Corrupt.ttf")
        try Data("not a real font file".utf8).write(to: corruptURL)
        do {
            _ = try service.importFont(from: corruptURL)
            Issue.record("Expected invalidOrCorruptFont error")
        } catch let error as FontImportError {
            if case .invalidOrCorruptFont = error {
                // expected
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }

        // 4. Valid font import with unsafe filename characters (path traversal / TeX chars)
        guard let systemFont = sampleSystemFontURL() else {
            Issue.record("No sample macOS system font found for testing")
            return
        }
        let unsafeSubdir = stagingDir.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: unsafeSubdir, withIntermediateDirectories: true)
        let unsafeFontURL = unsafeSubdir.appendingPathComponent("..evil {font}%$#.\(systemFont.pathExtension)")
        try Data(contentsOf: systemFont).write(to: unsafeFontURL)

        let record = try service.importFont(from: unsafeFontURL)
        #expect(!record.fileName.contains("/"))
        #expect(!record.fileName.contains(".."))
        #expect(!record.fileName.contains("{"))
        #expect(!record.fileName.contains("}"))
        #expect(!record.fileName.contains("%"))
        #expect(service.fontFileURL(for: record).deletingLastPathComponent().standardizedFileURL == service.fontsDirectory)
        #expect(FileManager.default.fileExists(atPath: service.fontFileURL(for: record).path))
        #expect(FileManager.default.fileExists(atPath: service.manifestURL.path))

        // 5. Duplicate detection
        do {
            _ = try service.importFont(from: unsafeFontURL)
            Issue.record("Expected duplicateFont error")
        } catch let error as FontImportError {
            if case .duplicateFont = error {
                // expected
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }

        // 6. Manifest reload & rename
        let loaded = try service.loadManifest()
        #expect(loaded.count == 1)
        #expect(loaded.first?.id == record.id)

        let renamed = try service.renameFont(id: record.id, newDisplayName: "Custom Studio Font")
        #expect(renamed.displayName == "Custom Studio Font")
        #expect(try service.loadManifest().first?.displayName == "Custom Studio Font")

        #expect(throws: FontImportError.self) {
            _ = try service.renameFont(id: record.id, newDisplayName: "   ")
        }

        // 7. Register all & delete
        let registered = service.registerAllStoredFonts()
        #expect(registered.count == 1)

        try service.deleteFont(id: record.id)
        #expect(try service.loadManifest().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: service.fontFileURL(for: record).path))

        // 8. System font discovery
        let allFamilies = service.systemFontFamilies(monospaceOnly: false)
        let monoFamilies = service.systemFontFamilies(monospaceOnly: true)
        #expect(!allFamilies.isEmpty)
        #expect(!monoFamilies.isEmpty)
        #expect(monoFamilies.count <= allFamilies.count)
    }

    @Test @MainActor func documentViewModelFontActionsAndUserDefaultsPersistence() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPVMFontTests-\(UUID().uuidString)", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        let stagingDir = tempRoot.appendingPathComponent("Staging", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let service = FontLibraryService(storageDirectory: storageDir)
        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.defaultTemplate,
            fontLibraryService: service,
            userDefaults: defaults,
            compileOnInit: false
        )
        vm.autoCompileEnabled = false

        // Editor font & size persistence + clamping
        vm.selectEditorFont("Menlo")
        vm.editorFontSize = 30.0
        #expect(vm.editorFontSize == 24.0)
        vm.editorFontSize = 6.0
        #expect(vm.editorFontSize == 10.0)
        vm.editorFontSize = 16.5

        let vmReloaded = DocumentViewModel(
            initialTemplate: LaTeXCatalog.defaultTemplate,
            fontLibraryService: service,
            userDefaults: defaults,
            compileOnInit: false
        )
        #expect(vmReloaded.editorFontName == "Menlo")
        #expect(vmReloaded.editorFontSize == 16.5)

        vmReloaded.resetEditorFontToDefault()
        #expect(vmReloaded.editorFontName == "")
        #expect(vmReloaded.editorFontSize == 13.5)

        // Custom font import, preamble injection, replacement, rename, delete
        guard let systemFont = sampleSystemFontURL() else {
            Issue.record("No sample macOS system font found for testing")
            return
        }
        let stagedFont = stagingDir.appendingPathComponent("TestDisplayFont.\(systemFont.pathExtension)")
        try Data(contentsOf: systemFont).write(to: stagedFont)

        await vm.importCustomFontsAsync(urls: [stagedFont])
        #expect(vm.customFonts.count == 1)
        #expect(!vm.isImportingFont)
        #expect(vm.fontErrorMessage == nil)
        #expect(vm.fontSuccessMessage != nil)

        if let imported = vm.customFonts.first {
            vm.renameCustomFont(imported, to: "Studio Sans")
            #expect(vm.customFonts.first?.displayName == "Studio Sans")

            vm.applyCustomFontToDocument(vm.customFonts[0], role: .main)
            #expect(vm.sourceText.contains("\\usepackage{fontspec}"))
            #expect(vm.sourceText.contains("\\setmainfont{\(imported.fileName)}"))

            // Applying another main font replaces existing \setmainfont rather than duplicating
            vm.applySystemFontToDocument(familyName: "Georgia", role: .main)
            #expect(vm.sourceText.contains("\\setmainfont{Georgia}"))
            #expect(!vm.sourceText.contains("\\setmainfont{\(imported.fileName)}"))

            // Custom family command sanitization
            vm.applyCustomFontToDocument(vm.customFonts[0], role: .customFamily, customCommand: "\\my_font-1!")
            #expect(vm.sourceText.contains("\\newfontfamily\\myfont{\(imported.fileName)}"))

            // Deleting font currently selected in editor resets editorFontName
            vm.selectEditorFont(imported.postScriptName)
            vm.deleteCustomFont(vm.customFonts[0])
            #expect(vm.customFonts.isEmpty)
            #expect(vm.editorFontName == "")
        }

        // CTAN preset
        if let preset = LaTeXCatalog.ctanFontPresets.first {
            vm.applyCTANFontPreset(preset)
            #expect(vm.sourceText.contains(preset.usepackageStatement))
        }

        vm.clearFontFeedback()
        #expect(vm.fontErrorMessage == nil)
        #expect(vm.fontSuccessMessage == nil)
    }

    @Test func tectonicFontEnvironmentAndAutoCompleteAndContextSuggestions() throws {
        // 1. Tectonic env injection (drops TEXINPUTS, avoids //, rejects ':' in path)
        var env: [String: String] = ["OPENTYPEFONTS": "/existing/fonts"]
        let fontDir = URL(fileURLWithPath: "/tmp/LaTeXaPFontsTest")
        let colonDir = URL(fileURLWithPath: "/tmp/Bad:ColonDir")
        TectonicService.injectFontEnvironment(fontDirectories: [fontDir, colonDir], into: &env)
        #expect(env["OPENTYPEFONTS"] == "/tmp/LaTeXaPFontsTest:/existing/fonts")
        #expect(env["TTFONTS"] == "/tmp/LaTeXaPFontsTest:")
        #expect(env["OSFONTDIR"] == "/tmp/LaTeXaPFontsTest:")
        #expect(env["TEXINPUTS"] == nil)

        // 2. Autocomplete for fontspec commands and brace font arguments
        let customRecord = CustomFontRecord(
            displayName: "Fira Code",
            familyName: "Fira Code",
            postScriptName: "FiraCode-Regular",
            styleName: "Regular",
            fileName: "FiraCode-Regular.ttf",
            format: .ttf,
            isMonospace: true,
            fileSizeBytes: 12345
        )

        let cmdDoc = "\\setma"
        let cmdQuery = LaTeXAutoCompleteEngine.extractQuery(in: cmdDoc, cursorLocation: (cmdDoc as NSString).length)
        #expect(cmdQuery != nil)
        if let cmdQuery {
            let cmdSuggestions = LaTeXAutoCompleteEngine.suggestions(for: cmdQuery, in: cmdDoc)
            #expect(cmdSuggestions.contains(where: { $0.trigger == "\\setmainfont" }))
        }

        let fontArgDoc = "\\setmainfont{Fira"
        let fontQuery = LaTeXAutoCompleteEngine.extractQuery(in: fontArgDoc, cursorLocation: (fontArgDoc as NSString).length)
        #expect(fontQuery?.enclosingCommand == "font")
        #expect(fontQuery?.prefix == "Fira")
        if let fontQuery {
            let fontSuggestions = LaTeXAutoCompleteEngine.suggestions(
                for: fontQuery,
                in: fontArgDoc,
                customFonts: [customRecord]
            )
            #expect(fontSuggestions.first?.trigger == "FiraCode-Regular.ttf")
            #expect(fontSuggestions.first?.category == "font")
        }

        let newFamilyDoc = "\\newfontfamily{\\heading}{Fira"
        let newFamilyQuery = LaTeXAutoCompleteEngine.extractQuery(in: newFamilyDoc, cursorLocation: (newFamilyDoc as NSString).length)
        #expect(newFamilyQuery?.enclosingCommand == "font")
        #expect(newFamilyQuery?.prefix == "Fira")

        // 3. ContextSuggestionsEngine detects fontspec font-not-found diagnostics
        let docMissingFontspec = """
        \\documentclass{article}
        \\begin{document}
        Hello
        \\end{document}
        """
        let fontDiag = LaTeXDiagnostic(
            line: 2,
            severity: .error,
            message: "Package fontspec Error: The font \"NonExistent\" cannot be found."
        )
        let advice = ContextSuggestionsEngine.analyze(source: docMissingFontspec, cursorLine: 2, diagnostics: [fontDiag])
        #expect(advice.items.contains(where: { $0.category == "Fonts" && $0.packageToInsert == "fontspec" }))
    }

    @Test func fontSecurityHardeningRegressionTests() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPFontSecTests-\(UUID().uuidString)", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let service = FontLibraryService(storageDirectory: storageDir)

        // 1. Reject non-file URLs
        let remoteURL = URL(string: "https://example.com/EvilFont.ttf")!
        #expect(throws: FontImportError.self) {
            _ = try service.importFont(from: remoteURL)
        }

        // 2. Reject symlinks as import source
        if let systemFont = sampleSystemFontURL() {
            let linkURL = tempRoot.appendingPathComponent("SymlinkFont.\(systemFont.pathExtension)")
            try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: systemFont)
            #expect(throws: FontImportError.self) {
                _ = try service.importFont(from: linkURL)
            }
        }

        // 3. TeX metacharacter sanitization & empty-target guard
        let sanitized = FontLibraryService.sanitizeTeXArgument("MyFont{}\\input%$#&~^_[]\t\n")
        #expect(sanitized == "MyFontinput")
        #expect(service.generateSystemFontspecBlock(familyName: "{}\\#$%", role: .main) == "")

        // 4. Autocomplete sanitizes malicious font.fileName
        let maliciousRecord = CustomFontRecord(
            displayName: "Bad",
            familyName: "Bad",
            postScriptName: "Bad",
            styleName: "Regular",
            fileName: "Bad}\\write18{id}.ttf",
            format: .ttf,
            isMonospace: false,
            fileSizeBytes: 100
        )
        let q = LaTeXAutoCompleteEngine.extractQuery(in: "\\setmainfont{Bad", cursorLocation: 16)!
        let items = LaTeXAutoCompleteEngine.suggestions(for: q, in: "\\setmainfont{Bad", customFonts: [maliciousRecord])
        #expect(items.first?.trigger == "Badwrite18id.ttf")

        // 5. Tampered manifest entries (e.g. fileName == "fonts.json" or "../escape.ttf") are filtered out
        let tamperedManifest = FontLibraryManifest(
            schemaVersion: 1,
            fonts: [
                CustomFontRecord(
                    id: UUID(),
                    displayName: "Tampered",
                    familyName: "Tampered",
                    postScriptName: "Tampered",
                    styleName: "Regular",
                    fileName: "fonts.json",
                    format: .ttf,
                    isMonospace: false,
                    fileSizeBytes: 10
                ),
                CustomFontRecord(
                    id: UUID(),
                    displayName: "Traversal",
                    familyName: "Traversal",
                    postScriptName: "Traversal",
                    styleName: "Regular",
                    fileName: "../outside.ttf",
                    format: .ttf,
                    isMonospace: false,
                    fileSizeBytes: 10
                )
            ]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(tamperedManifest).write(to: service.manifestURL)
        #expect(try service.loadManifest().isEmpty)
        #expect(FileManager.default.fileExists(atPath: service.manifestURL.path))
    }

    // MARK: - v0.2.0 Academic Paper Authoring Suite Tests

    @Test func academicModelsCitationFormattingAndSanitization() {
        #expect(CitationCommandStyle.cite.format(key: "vaswani2017") == "\\cite{vaswani2017}")
        #expect(CitationCommandStyle.parencite.format(key: "vaswani2017", pageLocator: "p. 12") == "\\parencite[p. 12]{vaswani2017}")
        #expect(CitationCommandStyle.textcite.format(key: "knuth1984", pageLocator: "ch. 3") == "\\textcite[ch. 3]{knuth1984}")
        #expect(CitationCommandStyle.autocite.format(key: "doe2025") == "\\autocite{doe2025}")
        #expect(CitationCommandStyle.footcite.format(key: "doe2025") == "\\footcite{doe2025}")

        // Injection resistance in cite keys and page locators
        let maliciousCite = CitationCommandStyle.parencite.format(key: "bad}\\write18{id", pageLocator: "p. 5]{evil\\input{x}")
        #expect(!maliciousCite.contains("\\write18"))
        #expect(!maliciousCite.contains("p. 5]{evil"))
        #expect(!maliciousCite.contains("\\input"))

        // TeX text escaping and external metadata sanitization
        let escaped = AcademicSanitizer.escapeLaTeXText("R&D Results: 95% Accuracy_v2 \\write18{bad}")
        #expect(escaped.contains("R\\&D"))
        #expect(escaped.contains("95\\%"))
        #expect(escaped.contains("Accuracy\\_v2"))
        #expect(!escaped.contains("\\write18"))

        let extClean = AcademicSanitizer.sanitizeExternalMetadata("Deep Learning \\write18{id} & {Vision} % 100%")
        #expect(!extClean.contains("\\write18"))
        #expect(!extClean.contains("{"))
        #expect(!extClean.contains("}"))
        #expect(extClean.contains("\\&"))
        #expect(extClean.contains("\\%"))

        // Relative path validation blocks traversal, absolute paths, and backslashes
        #expect(AcademicSanitizer.validatedRelativeAssetPath("figures/plot-1.png") == "figures/plot-1.png")
        #expect(AcademicSanitizer.validatedRelativeAssetPath("../secret.png") == nil)
        #expect(AcademicSanitizer.validatedRelativeAssetPath("/etc/passwd") == nil)
        #expect(AcademicSanitizer.validatedRelativeAssetPath("figures\\plot.png") == nil)
        #expect(AcademicSanitizer.validatedRelativeAssetPath("C:figures/plot.png") == nil)
        #expect(AcademicSanitizer.sanitizeFigureFileName("../../evil {img}%.png") == "evil-img.png")
    }

    @Test func crossRefJSONParsingBibTeXParsingAndMerging() throws {
        let crossRefJSON = #"""
        {
          "status": "ok",
          "message": {
            "items": [
              {
                "DOI": "10.5555/3295222.3295349",
                "type": "proceedings-article",
                "title": ["Attention Is {All} You Need \\write18{id} & More"],
                "author": [
                  {"given": "Ashish", "family": "Vaswani"},
                  {"given": "Noam", "family": "Shazeer"}
                ],
                "container-title": ["Advances in Neural Information Processing Systems"],
                "published-print": {"date-parts": [[2017]]}
              }
            ]
          }
        }
        """#.data(using: .utf8)!

        let crossRefEntries = try BibliographyService.parseCrossRefWorksJSON(crossRefJSON)
        #expect(crossRefEntries.count == 1)
        if let first = crossRefEntries.first {
            #expect(first.entryType == "inproceedings")
            #expect(first.year == "2017")
            #expect(first.author.contains("Ashish Vaswani"))
            #expect(!first.title.contains("\\write18"))
            #expect(first.title.contains("\\&"))
            #expect(first.rawBibTeX.contains("@inproceedings{"))
        }

        // Balanced-brace BibTeX parsing & collision merging
        let bibSample = """
        @article{knuth1984,
          author = {Donald E. Knuth},
          title = {Literate {Programming} in {TeX}},
          journal = {The Computer Journal},
          year = {1984}
        }
        """
        let parsed = try BibliographyService.parseBibContent(bibSample)
        #expect(parsed.count == 1)
        #expect(parsed.first?.key == "knuth1984")
        #expect(parsed.first?.title == "Literate {Programming} in {TeX}")

        let duplicate = BibEntry(
            key: "knuth1984",
            entryType: "book",
            title: "The TeXbook",
            author: "Donald E. Knuth",
            year: "1984"
        )
        let merged = BibliographyService.mergeEntries([duplicate], intoExistingBibContent: bibSample, replaceDuplicates: false)
        #expect(merged.duplicateKeys == ["knuth1984"])
        #expect(merged.addedKeys == ["knuth19842"])
        let reparsed = try BibliographyService.parseBibContent(merged.mergedContent)
        #expect(reparsed.count == 2)

        // Malformed BibTeX throws line-numbered error
        let badBib = "\n\n@article{unclosed,\n  title = {Missing brace}"
        do {
            _ = try BibliographyService.parseBibContent(badBib, strict: true)
            Issue.record("Expected BibTeXError.syntaxError")
        } catch let err as BibTeXError {
            if case .syntaxError(let line, _) = err {
                #expect(line == 3)
            } else {
                Issue.record("Unexpected error variant: \(err)")
            }
        }

        // Multi-command citation & ref extraction
        let texSource = """
        See \\parencite[p. 4]{knuth1984, vaswani2017} and \\textcite{doe2024}.
        Compare \\cref{fig:results} with \\eqref{eq:loss}.
        """
        let citeUses = BibliographyService.extractCitations(from: texSource)
        #expect(citeUses.map(\.key) == ["knuth1984", "vaswani2017", "doe2024"])
        let refUses = BibliographyService.extractReferences(from: texSource)
        #expect(refUses.map(\.label) == ["fig:results", "eq:loss"])

        // Symlinked .bib file rejected
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("LaTeXaPBibSec-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let realBib = tempDir.appendingPathComponent("real.bib")
        let linkBib = tempDir.appendingPathComponent("link.bib")
        try bibSample.write(to: realBib, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: linkBib, withDestinationURL: realBib)
        #expect(throws: BibTeXError.self) {
            _ = try BibliographyService.parseBibFile(at: linkBib)
        }
    }

    @Test func academicPreflightChecksAndErrorDemystifier() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("LaTeXaPPreflight-\(UUID().uuidString)", isDirectory: true)
        let figsDir = tempDir.appendingPathComponent("figures", isDirectory: true)
        try FileManager.default.createDirectory(at: figsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: figsDir.appendingPathComponent("valid.png"))

        let entries = [
            BibEntry(key: "smith2024", entryType: "article", title: "Paper", author: "Smith", year: "2024"),
            BibEntry(key: "unused2020", entryType: "article", title: "Unused", author: "Old", year: "2020")
        ]
        let sourceWithIssues = #"""
        \documentclass{article}
        \usepackage{graphicx}
        \begin{document}
        \section{Intro}\label{sec:intro}
        We cite \parencite{smith2024} and \cite{missing2025}.
        See Section~\ref{sec:missing}.
        \includegraphics{figures/valid.png}
        \includegraphics{figures/nope.png}
        \includegraphics{/Users/someone/Desktop/abs.png}
        \end{document}
        """#

        let report = AcademicPreflightService.analyze(
            source: sourceWithIssues,
            bibEntries: entries,
            diagnostics: [LaTeXDiagnostic(line: 5, severity: .info, message: "Overfull \\hbox (8.2pt too wide) in paragraph at lines 5--5")],
            documentDirectory: tempDir,
            stats: AcademicDocumentStats(proseWordCount: 1200, abstractWordCount: 300, pageCount: 10),
            rubricTargets: RubricTargetConfig(targetProseWords: 1000, maxPageCount: 8, maxAbstractWords: 250)
        )
        #expect(!report.isSubmissionReady)
        #expect(report.unresolvedCitations == ["missing2025"])
        #expect(report.unresolvedReferences == ["sec:missing"])
        #expect(report.uncitedBibKeys == ["unused2020"])
        #expect(report.missingFigurePaths.contains("figures/nope.png"))
        #expect(report.missingFigurePaths.contains("/Users/someone/Desktop/abs.png"))
        #expect(report.items.contains(where: { $0.category == "Budget" }))
        #expect(report.items.contains(where: { $0.id == "missing-pkg-biblatex" && $0.fixOperation != nil }))

        // Clean source passes preflight
        let cleanSource = #"""
        \documentclass{article}
        \usepackage{graphicx}
        \usepackage[style=apa,backend=biber]{biblatex}
        \begin{document}
        \section{Intro}\label{sec:intro}
        See Section~\ref{sec:intro} and \parencite{smith2024}.
        \includegraphics{figures/valid.png}
        \end{document}
        """#
        let cleanReport = AcademicPreflightService.analyze(
            source: cleanSource,
            bibEntries: [entries[0]],
            diagnostics: [],
            documentDirectory: tempDir
        )
        #expect(cleanReport.isSubmissionReady)
        #expect(cleanReport.items.isEmpty)

        // Error Demystifier mapping
        let rawDoc = #"""
        \documentclass{article}
        \begin{document}
        Research & Development is fun.
        score_value = 42
        \qty{9.81}{m/s^2}
        \textbf{unclosed
        \end{document}
        """#
        let diags = [
            LaTeXDiagnostic(line: 3, severity: .error, message: "Misplaced alignment tab character &."),
            LaTeXDiagnostic(line: 4, severity: .error, message: "Missing $ inserted."),
            LaTeXDiagnostic(line: 5, severity: .error, message: "Undefined control sequence."),
            LaTeXDiagnostic(line: 6, severity: .error, message: "Runaway argument?")
        ]
        let demystified = ContextSuggestionsEngine.demystify(diagnostics: diags, source: rawDoc)
        #expect(demystified.count == 4)
        #expect(demystified[0].shortTitle.contains("'&'"))
        if case .replaceLine(let line, _, let replacement) = demystified[0].fixOperation {
            #expect(line == 3)
            #expect(replacement.contains("\\&"))
        } else {
            Issue.record("Expected replaceLine fix for unescaped &")
        }
        if case .replaceLine(let line, _, let replacement) = demystified[1].fixOperation {
            #expect(line == 4)
            #expect(replacement.contains("\\_"))
        } else {
            Issue.record("Expected replaceLine fix for underscore")
        }
        #expect(demystified[2].fixOperation == .insertPackage(packageName: "siunitx", options: ""))
        #expect(demystified[3].fixOperation == .appendMissingBrace(lineNumber: 6))
    }

    @Test func academicToolsGridCSVPGFPlotsAndSubfigures() {
        let csv = "Model, \"Accuracy, (%)\", Notes\nBaseline, 81.2, A & B\nOurs, 93.4, $x^2$ fast"
        let grid = AcademicToolsGenerator.csvToTableGrid(csv)
        #expect(grid.headers == ["Model", "Accuracy, (%)", "Notes"])
        #expect(grid.rows.count == 2)
        #expect(grid.rows[0][2] == "A & B")

        let roundtripCSV = AcademicToolsGenerator.tableGridToCSV(grid)
        #expect(roundtripCSV.contains("\"Accuracy, (%)\""))

        let booktabs = AcademicToolsGenerator.generateBooktabsTable(from: grid)
        #expect(booktabs.contains("\\toprule"))
        #expect(booktabs.contains("A \\& B"))
        #expect(booktabs.contains("Accuracy, (\\%)"))
        #expect(booktabs.contains("$x^2$"))

        // Numeric Line Chart
        let lineCfg = PGFPlotChartConfig(
            chartType: .line,
            title: "Training & Validation Loss",
            xLabel: "Epoch",
            yLabel: "Loss (%)",
            csvText: "Epoch, Train Loss\n1, 1.2\n2, 0.7\n3, 0.35"
        )
        let lineTeX = AcademicToolsGenerator.generatePGFPlotChart(from: lineCfg)
        #expect(lineTeX.contains("\\begin{axis}["))
        #expect(lineTeX.contains("Training \\& Validation Loss"))
        #expect(lineTeX.contains("(1, 1.2) (2, 0.7) (3, 0.35)"))

        // Categorical Bar Chart uses symbolic x coords
        let barCfg = PGFPlotChartConfig(
            chartType: .bar,
            title: "Benchmark",
            xLabel: "System",
            yLabel: "Score",
            csvText: "System, Score\nAlpha, 84\nBeta, 92"
        )
        let barTeX = AcademicToolsGenerator.generatePGFPlotChart(from: barCfg)
        #expect(barTeX.contains("ybar"))
        #expect(barTeX.contains("symbolic x coords={Alpha,Beta}"))

        // Side-by-side Subfigures + traversal guard
        let figCfg = FigureInsertConfig(
            primaryRelativePath: "../outside/a.png",
            secondaryRelativePath: "figures/b.png",
            widthFraction: 0.9,
            placement: "htbp",
            caption: "A & B Comparison",
            label: "comp-fig",
            primarySubcaption: "First",
            secondarySubcaption: "Second"
        )
        let figTeX = AcademicToolsGenerator.generateFigureSnippet(from: figCfg)
        #expect(figTeX.contains("\\begin{subfigure}"))
        #expect(!figTeX.contains("../outside"))
        #expect(figTeX.contains("figures/a.png"))
        #expect(figTeX.contains("figures/b.png"))
        #expect(figTeX.contains("\\label{fig:comp-fig}"))
    }

    @Test func latexAwareProseSpellCheckMaskingAndSuggestions() {
        let doc = #"""
        \documentclass{article}
        \usepackage{typppopackageinpreamble}
        \ExplSyntaxOn
        \tl_new:N \l_typppo_ignored_tl
        \ExplSyntaxOff
        \begin{document}
        % Commetn typo should be ignored
        See \parencite{nonexistentkey} and \ref{fig:badkeyname}.
        Equation $x_{typppo} + y = z$ and command \textbf{recieve}.
        \begin{equation}
          \alpha_{typppo} = 1
        \end{equation}
        Thiss sentnce has clear mispellings.
        \end{document}
        """#

        let masked = LaTeXSpellCheckService.maskedProseString(from: doc)
        #expect((masked as NSString).length == (doc as NSString).length)
        #expect(!masked.contains("typppopackageinpreamble"))
        #expect(!masked.contains("l_typppo_ignored_tl"))
        #expect(!masked.contains("Commetn"))
        #expect(!masked.contains("nonexistentkey"))
        #expect(!masked.contains("badkeyname"))
        #expect(!masked.contains("typppo"))
        #expect(masked.contains("recieve"))
        #expect(masked.contains("Thiss"))

        let issues = LaTeXSpellCheckService.scan(source: doc)
        let issueWords = Set(issues.map(\.word))
        #expect(!issueWords.contains("typppopackageinpreamble"))
        #expect(!issueWords.contains("nonexistentkey"))
        #expect(!issueWords.contains("typppo"))
        #expect(!issueWords.isDisjoint(with: ["recieve", "Thiss", "sentnce", "mispellings"]))
        if let hit = issues.first(where: { $0.word == "recieve" }) {
            #expect(hit.line == 9)
            #expect(hit.suggestions.contains("receive"))
        }
    }

    @Test func academicStatisticsAndPaperSetupWizardTemplates() {
        let tex = #"""
        \documentclass{article}
        \begin{document}
        \begin{abstract}
        This concise abstract contains eight simple prose words.
        \end{abstract}
        \section{Introduction}
        Only body prose words belong here \parencite{ref1}.
        \begin{equation}
        E = m c^2
        \end{equation}
        \begin{table}
        \begin{tabular}{cc}
        ColA & ColB \\
        \end{tabular}
        \end{table}
        \includegraphics{figures/fig1.png}
        \end{document}
        """#
        let stats = Expl3Linter.computeAcademicStatistics(
            source: tex,
            bibEntries: [BibEntry(key: "ref1", entryType: "article", title: "T", author: "A", year: "2024")],
            pageCount: 4
        )
        #expect(stats.abstractWordCount == 8)
        #expect(stats.figureCount == 1)
        #expect(stats.tableCount == 1)
        #expect(stats.referenceCount == 1)
        #expect(stats.pageCount == 4)
        #expect(stats.proseWordCount >= 12 && stats.proseWordCount <= 18)

        // All 7 academic templates + minimal-blank and 10 packages present
        let templateIDs = Set(LaTeXCatalog.templates.map(\.id))
        for expectedID in ["minimal-blank", "apa7-student", "ieee-conference", "acm-article", "mla-essay", "stem-lab-report", "university-thesis", "beamer-slides"] {
            #expect(templateIDs.contains(expectedID))
        }

        // Verify Overleaf-style minimal blank template structure and wizard generation
        let blank = LaTeXCatalog.blankTemplate
        #expect(blank.id == "minimal-blank")
        #expect(blank.content.contains("\\documentclass{article}"))
        #expect(blank.content.contains("\\usepackage{graphicx}"))
        #expect(blank.content.contains("\\title{Untitled Document}"))
        #expect(blank.content.contains("\\author{Author}"))
        #expect(blank.content.contains("\\date{\\today}"))
        #expect(blank.content.contains("\\maketitle"))
        #expect(blank.content.contains("\\section{Introduction}"))

        let blankWizardCfg = PaperSetupConfig(
            templateId: "minimal-blank",
            title: "",
            author: "",
            paperSize: .letterpaper,
            baseFontSizePt: 11,
            doubleSpacing: false,
            anonymizedBlindReview: false
        )
        let generatedBlank = LaTeXCatalog.generateWizardDocument(from: blankWizardCfg)
        #expect(generatedBlank.contains("\\documentclass[11pt,letterpaper]{article}"))
        #expect(generatedBlank.contains("\\title{Untitled Document}"))
        #expect(generatedBlank.contains("\\author{Author}"))
        #expect(!generatedBlank.contains("biblatex"))
        let pkgNames = Set(LaTeXCatalog.commonPackages.map(\.package))
        for expectedPkg in ["biblatex", "natbib", "pgfplots", "subcaption", "setspace", "lineno", "apa7", "IEEEtran", "acmart", "mhchem"] {
            #expect(pkgNames.contains(expectedPkg))
        }

        // Paper Wizard generation applies blind review, double spacing, and sanitizes metadata
        let wizardCfg = PaperSetupConfig(
            templateId: "apa7-student",
            title: "AI & Society: 100% Ready",
            author: "Jane Doe",
            institution: "State University",
            courseOrVenue: "CS 401",
            paperSize: .a4paper,
            baseFontSizePt: 11,
            doubleSpacing: true,
            anonymizedBlindReview: true,
            bibliographyStyle: .ieee
        )
        let generated = LaTeXCatalog.generateWizardDocument(from: wizardCfg)
        #expect(generated.contains("\\documentclass[11pt,a4paper]{article}"))
        #expect(generated.contains("AI \\& Society: 100\\% Ready"))
        #expect(generated.contains("Anonymous Author(s)"))
        #expect(!generated.contains("Jane Doe"))
        #expect(generated.contains("\\usepackage{lineno}"))
        #expect(generated.contains("\\linenumbers"))
        #expect(generated.contains("\\doublespacing"))
        #expect(generated.contains("style=ieee"))
    }

    @Test func tectonicStagingAndSubmissionBundleExportAndSecurity() async throws {
        // 1x1 transparent PNG
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let pngData = Data(base64Encoded: pngBase64)!

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPExportTests-\(UUID().uuidString)", isDirectory: true)
        let projDir = tempRoot.appendingPathComponent("Project", isDirectory: true)
        let figsDir = projDir.appendingPathComponent("figures", isDirectory: true)
        try FileManager.default.createDirectory(at: figsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let figURL = figsDir.appendingPathComponent("chart.png")
        try pngData.write(to: figURL)

        // Create an outside secret file & symlinked figure to verify security guards
        let secretURL = tempRoot.appendingPathComponent("secret.png")
        try pngData.write(to: secretURL)
        let symlinkFigURL = figsDir.appendingPathComponent("symlinked.png")
        try FileManager.default.createSymbolicLink(at: symlinkFigURL, withDestinationURL: secretURL)

        let source = #"""
        \documentclass{article}
        \usepackage{graphicx}
        \author{Real Author Name}
        \begin{document}
        % Secret internal comment
        Hello World.
        \begin{figure}[htbp]
          \centering
          \includegraphics[width=0.5\textwidth]{figures/chart.png}
        \end{figure}
        \includegraphics{figures/symlinked.png}
        \input{../secret}
        \end{document}
        """#

        let bibContent = """
        @article{demo2026,
          author = {Author, A.},
          title = {Demo Paper},
          year = {2026}
        }
        """

        // 1. Verify TectonicService stages figures/ and references.bib into buildDir and ignores traversal keys
        let tectonic = TectonicService()
        let compileRes = await tectonic.compile(
            source: #"""
            \documentclass{article}
            \usepackage{graphicx}
            \begin{document}
            \includegraphics[width=0.4\textwidth]{figures/chart.png}
            \end{document}
            """#,
            documentDirectory: nil,
            fontDirectories: [],
            additionalTextFiles: ["references.bib": bibContent, "../escape.bib": "bad"],
            assetSearchDirectories: [figsDir]
        )
        #expect(compileRes.success, "Expected staged figure compilation to pass. Log: \(compileRes.logOutput)")

        // 2. Verify SubmissionExportService produces clean .zip with anonymization + comment stripping + security guards
        let zipURL = tempRoot.appendingPathComponent("my-submission.zip")
        let exportResult = try await SubmissionExportService.exportBundle(
            source: source,
            mainFileName: "paper.tex",
            destinationZipURL: zipURL,
            managedBibContent: bibContent,
            documentDirectory: projDir,
            stripComments: true,
            anonymize: true,
            verifyCompileWithTectonic: false
        )
        #expect(FileManager.default.fileExists(atPath: exportResult.zipURL.path))
        #expect(exportResult.includedFiles.contains("paper.tex"))
        #expect(exportResult.includedFiles.contains("references.bib"))
        #expect(exportResult.includedFiles.contains("figures/chart.png"))
        #expect(!exportResult.includedFiles.contains("figures/symlinked.png"))
        #expect(exportResult.preflightWarnings.contains(where: { $0.contains("../secret") }))

        // Inspect extracted contents via ditto
        let unpackDir = tempRoot.appendingPathComponent("Unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: unpackDir, withIntermediateDirectories: true)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-x", "-k", zipURL.path, unpackDir.path]
        try proc.run()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)

        let bundledTeX = try String(
            contentsOf: unpackDir.appendingPathComponent("my-submission/paper.tex"),
            encoding: .utf8
        )
        #expect(!bundledTeX.contains("Real Author Name"))
        #expect(bundledTeX.contains("Anonymous Author(s)"))
        #expect(bundledTeX.contains("\\linenumbers"))
        #expect(!bundledTeX.contains("Secret internal comment"))
    }

    @Test @MainActor func documentViewModelAcademicWorkflows() async throws {
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let pngData = Data(base64Encoded: pngBase64)!

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPVMAcademic-\(UUID().uuidString)", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        let tempFigs = tempRoot.appendingPathComponent("TempFigures", isDirectory: true)
        let sourceStaging = tempRoot.appendingPathComponent("SourceImages", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceStaging, withIntermediateDirectories: true)

        let suiteName = "LaTeXaPAcademicTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.defaultTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: storageDir),
            userDefaults: defaults,
            tempFiguresDirectory: tempFigs,
            compileOnInit: false
        )
        vm.autoCompileEnabled = false

        // 1. Rubric Targets + Spellcheck persistence
        vm.updateRubricTargets(RubricTargetConfig(targetProseWords: 2000, maxPageCount: 6, maxAbstractWords: 200, studentModeHideExpl3: true))
        vm.proseSpellCheckEnabled = true

        let vm2 = DocumentViewModel(
            initialTemplate: LaTeXCatalog.defaultTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: storageDir),
            userDefaults: defaults,
            tempFiguresDirectory: tempFigs,
            compileOnInit: false
        )
        #expect(vm2.rubricTargets.targetProseWords == 2000)
        #expect(vm2.rubricTargets.studentModeHideExpl3 == true)
        #expect(vm2.proseSpellCheckEnabled == true)

        // 2. Bib import, style switch, and caret citation insertion
        let sampleEntry = BibEntry(
            key: "vaswani2017attention",
            entryType: "inproceedings",
            title: "Attention Is All You Need",
            author: "Ashish Vaswani",
            year: "2017"
        )
        vm.importBibEntry(sampleEntry)
        #expect(vm.managedBibContent.contains("vaswani2017attention"))
        #expect(vm.bibEntries.contains(where: { $0.key == "vaswani2017attention" }))

        vm.applyBibliographyStyle(.ieee)
        #expect(vm.sourceText.contains("style=ieee"))
        #expect(vm.sourceText.contains("\\addbibresource{references.bib}"))

        vm.insertFormattedCitation(sampleEntry, style: .parencite, pageLocator: "p. 7")
        #expect(vm.pendingEditorInsertion?.text == "\\parencite[p. 7]{vaswani2017attention}")

        // 3. Blind review & double spacing toggles
        vm.toggleBlindReview(true)
        #expect(vm.isBlindReviewEnabled)
        #expect(vm.sourceText.contains("\\linenumbers"))
        vm.toggleBlindReview(false)
        #expect(!vm.sourceText.contains("\\linenumbers"))

        vm.toggleDoubleSpacing(true)
        #expect(vm.isDoubleSpacedEnabled)
        #expect(vm.sourceText.contains("\\doublespacing"))
        vm.toggleDoubleSpacing(false)
        #expect(!vm.sourceText.contains("\\doublespacing"))

        // 4. 1-Click Academic Fix Operations
        vm.sourceText = "\\documentclass{article}\n\\begin{document}\nA & B\n\\end{document}"
        vm.applyAcademicFix(.replaceLine(lineNumber: 3, originalSubstring: "A & B", replacement: "A \\& B"))
        #expect(vm.sourceText.contains("A \\& B"))
        vm.applyAcademicFix(.insertPackage(packageName: "booktabs", options: ""))
        #expect(vm.sourceText.contains("\\usepackage{booktabs}"))

        // 5. Spreadsheet Table, PGFPlot Chart & Relative Figure insertion
        vm.insertSpreadsheetTable()
        #expect(vm.pendingEditorInsertion?.text.contains("\\begin{table}") == true)

        vm.insertPGFPlotChart()
        #expect(vm.sourceText.contains("\\usepackage{pgfplots}"))
        #expect(vm.pendingEditorInsertion?.text.contains("\\begin{axis}") == true)

        let rawImg = sourceStaging.appendingPathComponent("My Plot.png")
        try pngData.write(to: rawImg)
        vm.insertFigureWithConfig(
            sourceURL: rawImg,
            secondaryURL: nil,
            config: FigureInsertConfig(caption: "Loss curve", label: "fig:loss")
        )
        #expect(vm.sourceText.contains("\\usepackage{graphicx}"))
        #expect(vm.pendingEditorInsertion?.text.contains("figures/My-Plot.png") == true)
        #expect(FileManager.default.fileExists(atPath: tempFigs.appendingPathComponent("My-Plot.png").path))

        // 6. Autocomplete supports \parencite and \textcite from managed bibEntries
        let citeDoc = "\\textcite{vas"
        let q = LaTeXAutoCompleteEngine.extractQuery(in: citeDoc, cursorLocation: (citeDoc as NSString).length)
        #expect(q?.enclosingCommand == "cite")
        if let q {
            let suggestions = LaTeXAutoCompleteEngine.suggestions(for: q, in: citeDoc, bibEntries: vm.bibEntries)
            #expect(suggestions.first?.trigger == "vaswani2017attention")
        }

        // 7. New Blank Document & \emph -> \textit alias toggles
        vm.createNewBlankDocument()
        #expect(vm.sourceText == LaTeXCatalog.blankTemplate.content)
        #expect(!vm.isEmphAliasToTextitEnabled)

        vm.toggleEmphToTextitAlias(true)
        #expect(vm.isEmphAliasToTextitEnabled)
        #expect(vm.sourceText.contains("\\let\\emph\\textit"))
        if let aliasRange = vm.sourceText.range(of: "\\let\\emph\\textit"),
           let beginDocRange = vm.sourceText.range(of: "\\begin{document}") {
            #expect(aliasRange.lowerBound < beginDocRange.lowerBound)
        }
        let detectedAliases = LaTeXAutoCompleteEngine.extractDocumentDefinedCommands(from: vm.sourceText)
        #expect(detectedAliases.contains(where: { $0.trigger == "\\emph" && $0.signature == "→ \\textit" }))

        vm.toggleEmphToTextitAlias(false)
        #expect(!vm.isEmphAliasToTextitEnabled)
        #expect(!vm.sourceText.contains("\\let\\emph\\textit"))

        if let aliasSnippet = LaTeXCatalog.snippets.first(where: { $0.id == "alias-emph-textit" }) {
            vm.insertSnippet(aliasSnippet)
            #expect(vm.isEmphAliasToTextitEnabled)
            #expect(vm.sourceText.contains("\\let\\emph\\textit"))
            vm.toggleEmphToTextitAlias(false)
        }
    }

    @Test @MainActor func phase3SecurityAndEdgeCaseRegressions() async throws {
        // 1. Inline math brace-breakout & command allowlist (#44 Finding 1)
        let braceBreakout = AcademicSanitizer.escapeLaTeXText(#"Title $}$ \def\x{evil}$"#, allowSafeInlineMath: true)
        #expect(!braceBreakout.contains(#"\def"#))
        #expect(!braceBreakout.contains("}$"))
        #expect(braceBreakout.contains(#"\$"#))
        #expect(braceBreakout.contains(#"\}"#))

        let csnameAttack = AcademicSanitizer.escapeLaTeXText(#"$\csname openin\endcsname$"#, allowSafeInlineMath: true)
        #expect(!csnameAttack.contains(#"\csname"#))
        #expect(csnameAttack.contains(#"\textbackslash{}"#))

        let safeMath = AcademicSanitizer.escapeLaTeXText(#"Accuracy $10^{-3}$ with $\alpha$"#, allowSafeInlineMath: true)
        #expect(safeMath == #"Accuracy $10^{-3}$ with $\alpha$"#)

        // 2. Unsanitized network BibEntry & \bibitem passthrough (#44 Finding 2)
        let dirtyEntry = BibEntry(
            key: "evil}{\\write18{id}",
            entryType: "article",
            title: #"Paper Title}\input{/etc/passwd}"#,
            author: #"Alice \immediate\write18{ls}"#,
            year: "2026}{bad",
            venue: "Conf % secret",
            rawBibTeX: "@preamble{\"\\write18{pwn}\"}\n@article{evil, title={raw}}"
        )
        let sanitizedNet = BibliographyService.sanitizeNetworkEntry(dirtyEntry)
        #expect(!sanitizedNet.rawBibTeX.contains("@preamble"))
        #expect(!sanitizedNet.rawBibTeX.contains(#"\write18"#))
        #expect(!sanitizedNet.rawBibTeX.contains(#"\input"#))
        #expect(sanitizedNet.rawBibTeX.contains(#"\%"#))

        // 3. SSRF validation for RFC1918, CGNAT, IPv6 ULA/link-local/mapped, localhost, single-label (#44 Finding 3)
        let blockedURLs = [
            "http://172.16.0.1/meta",
            "http://172.31.255.254/",
            "http://100.64.0.1/cgnat",
            "http://10.0.0.1/internal",
            "http://192.168.1.1/",
            "http://169.254.169.254/latest/meta-data/",
            "http://127.0.0.1:8080/",
            "http://0.0.0.0/",
            "http://[::1]/",
            "http://[fe80::1]/",
            "http://[fc00::1]/",
            "http://[fd12:3456:789a::1]/",
            "http://[::ffff:127.0.0.1]/",
            "http://[::ffff:172.16.0.5]/",
            "http://localhost/admin",
            "http://api.internal/secret",
            "http://printer.local/",
            "http://intranet/path",
            "ftp://example.org/file"
        ]
        for bad in blockedURLs {
            #expect(BibliographyService.validatedExternalWebURL(bad) == nil, "Expected SSRF guard to block \(bad)")
        }
        #expect(BibliographyService.validatedExternalWebURL("https://example.org/paper") != nil)
        #expect(BibliographyService.validatedExternalWebURL("https://arxiv.org/abs/2305.12345") != nil)

        // 4. PGFPlots finite decimal coordinate enforcement (#44 Finding 5)
        let badPlotCfg = PGFPlotChartConfig(
            chartType: .line,
            title: "Finite Check",
            xLabel: "X",
            yLabel: "Y",
            csvText: "x, y\nnan, 1.0\ninf, 2.0\n0x10, 3.0\n1.5, 4.0"
        )
        let plotTeX = AcademicToolsGenerator.generatePGFPlotChart(from: badPlotCfg)
        #expect(plotTeX.contains("symbolic x coords={nan,inf,0x10,1.5}"))

        let numPlotCfg = PGFPlotChartConfig(
            chartType: .line,
            title: "Numeric Check",
            xLabel: "X",
            yLabel: "Y",
            csvText: "x, y\n1e0, 2.0\n3.00, 4.0"
        )
        let numPlotTeX = AcademicToolsGenerator.generatePGFPlotChart(from: numPlotCfg)
        #expect(!numPlotTeX.contains("symbolic x coords"))
        #expect(numPlotTeX.contains("(1, 2) (3, 4)"))

        // 5. Spellcheck preserves prose inside brackets while masking attached command options (#45 Item 5)
        let bracketDoc = #"""
        \documentclass{article}
        \begin{document}
        Results hold \parencite[p. 12]{smith2024} [see Appndix A] for details.
        \begin{figure}[htbp]
        \centering
        \caption{Figure caption}
        \end{figure}
        \end{document}
        """#
        let maskedBrackets = LaTeXSpellCheckService.maskedProseString(from: bracketDoc)
        #expect(!maskedBrackets.contains("htbp"))
        #expect(!maskedBrackets.contains("smith2024"))
        #expect(maskedBrackets.contains("Appndix"))
        let bracketIssues = LaTeXSpellCheckService.scan(source: bracketDoc)
        #expect(bracketIssues.contains(where: { $0.word == "Appndix" }))

        // 6. Symlinked figures/ directory, dropped-image validation, stale bib reset, & dotted parent dir (#44.4, #44.5, #45.5)
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let pngData = Data(base64Encoded: pngBase64)!

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPPhase3Tests-\(UUID().uuidString)", isDirectory: true)
        let outsideDir = tempRoot.appendingPathComponent("OutsideTarget", isDirectory: true)
        let projWithSymlinkFigs = tempRoot.appendingPathComponent("ProjSymlink", isDirectory: true)
        let cleanProj = tempRoot.appendingPathComponent("CleanProj", isDirectory: true)
        let dottedFigsDir = cleanProj.appendingPathComponent("figures/v1.0", isDirectory: true)
        let isolatedTectonicDir = tempRoot.appendingPathComponent("IsolatedBuild", isDirectory: true)
        let tempFigs = tempRoot.appendingPathComponent("TempFigs", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)

        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projWithSymlinkFigs, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dottedFigsDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: projWithSymlinkFigs.appendingPathComponent("figures"),
            withDestinationURL: outsideDir
        )

        let suiteName = "LaTeXaPPhase3VM.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let validImg = tempRoot.appendingPathComponent("valid.png")
        try pngData.write(to: validImg)
        let symlinkImg = tempRoot.appendingPathComponent("evil-link.png")
        try FileManager.default.createSymbolicLink(at: symlinkImg, withDestinationURL: validImg)
        let txtFile = tempRoot.appendingPathComponent("not-image.txt")
        try "hello".write(to: txtFile, atomically: true, encoding: .utf8)

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.defaultTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: storageDir),
            userDefaults: defaults,
            tempFiguresDirectory: tempFigs,
            compileOnInit: false
        )
        vm.autoCompileEnabled = false

        // Append sanitized \bibitem
        vm.appendBibItemToSource(dirtyEntry)
        #expect(!vm.sourceText.contains(#"\write18"#))
        #expect(!vm.sourceText.contains(#"\input{/etc/passwd}"#))

        // Drop validation rejects symlinks and non-image extensions before opening sheet
        vm.handleDroppedImageURL(symlinkImg)
        #expect(vm.pendingDroppedFigureURL == nil)
        #expect(!vm.showFigureAssistantSheet)

        vm.handleDroppedImageURL(txtFile)
        #expect(vm.pendingDroppedFigureURL == nil)
        #expect(!vm.showFigureAssistantSheet)

        vm.handleDroppedImageURL(validImg)
        #expect(vm.pendingDroppedFigureURL != nil)
        #expect(vm.showFigureAssistantSheet)
        vm.showFigureAssistantSheet = false
        vm.pendingDroppedFigureURL = nil

        // Reject writing into symlinked <docDir>/figures
        let symlinkDocURL = projWithSymlinkFigs.appendingPathComponent("main.tex")
        try "\\documentclass{article}\n\\begin{document}\nHi\n\\end{document}".write(to: symlinkDocURL, atomically: true, encoding: .utf8)
        vm.currentFileURL = symlinkDocURL
        #expect(vm.copyImageAssetToProjectFigures(from: validImg) == nil)
        #expect(!FileManager.default.fileExists(atPath: outsideDir.appendingPathComponent("valid.png").path))

        // Open document without sibling references.bib clears previous managedBibContent
        vm.managedBibContent = "@article{stale, title={Stale}, author={X}, year={2020}}"
        vm.bibLookupError = "Old error"
        vm.bibSearchResults = [dirtyEntry]
        let plotPng = dottedFigsDir.appendingPathComponent("plot.png")
        try pngData.write(to: plotPng)
        let cleanDocURL = cleanProj.appendingPathComponent("paper.tex")
        try "\\documentclass{article}\n\\usepackage{graphicx}\n\\begin{document}\n\\includegraphics{figures/v1.0/plot}\n\\end{document}"
            .write(to: cleanDocURL, atomically: true, encoding: .utf8)

        #expect(vm.loadDocumentFromDisk(at: cleanDocURL))
        #expect(vm.managedBibContent.isEmpty)
        #expect(vm.bibSearchResults.isEmpty)
        #expect(vm.bibLookupError == nil)

        // Preflight pathExtension check probes extension on dotted parent folder `figures/v1.0/plot`
        let report = AcademicPreflightService.analyze(
            source: vm.sourceText,
            bibEntries: [],
            diagnostics: [],
            documentDirectory: cleanProj
        )
        #expect(report.missingFigurePaths.isEmpty)

        // Bundle export also resolves dotted parent folder extensionless figure `figures/v1.0/plot` -> `figures/v1.0/plot.png`
        let dottedZip = tempRoot.appendingPathComponent("dotted-submission.zip")
        let dottedExport = try await SubmissionExportService.exportBundle(
            source: vm.sourceText,
            mainFileName: "paper.tex",
            destinationZipURL: dottedZip,
            documentDirectory: cleanProj,
            verifyCompileWithTectonic: false
        )
        #expect(dottedExport.includedFiles.contains("figures/v1.0/plot.png"))

        // Isolated TectonicService build workspace compiles without touching global workspace
        let isolatedTectonic = TectonicService(workspaceDirectory: isolatedTectonicDir)
        let isoRes = await isolatedTectonic.compile(source: "\\documentclass{article}\\begin{document}Isolated\\end{document}")
        #expect(isoRes.success)
        #expect(isoRes.pdfURL?.path.hasPrefix(isolatedTectonicDir.standardizedFileURL.path) == true)

        // Clean submission bundle export with isolated Tectonic verification compile enabled
        let verifiedZip = tempRoot.appendingPathComponent("verified-submission.zip")
        let verifiedSource = "\\documentclass{article}\n\\usepackage{graphicx}\n\\begin{document}\n\\includegraphics{figures/v1.0/plot.png}\n\\end{document}"
        let verifiedExport = try await SubmissionExportService.exportBundle(
            source: verifiedSource,
            mainFileName: "paper.tex",
            destinationZipURL: verifiedZip,
            documentDirectory: cleanProj,
            verifyCompileWithTectonic: true
        )
        #expect(verifiedExport.compiledCleanly)
        #expect(verifiedExport.includedFiles.contains("figures/v1.0/plot.png"))
    }

    // MARK: - v0.3.0 GitHub Repository Multi-Project Storage Tests

    @Test func gitHubWorkspaceModelsValidationAndAPIParsing() throws {
        // 1. Default human-readable commit message & newline sanitization
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 11
        comps.day = 17
        comps.hour = 14
        comps.minute = 25
        let fixedDate = Calendar(identifier: .gregorian).date(from: comps)!
        let commitMsg = GitHubWorkspaceValidator.defaultCommitMessage(projectName: "CS229\nFinal Paper", at: fixedDate)
        #expect(commitMsg == "Update CS229 Final Paper — 2026-11-17 14:25")

        // 2. Slug validation & slugification
        #expect(GitHubWorkspaceValidator.slugifyProjectName("CS229 Final Paper!") == "cs229-final-paper")
        #expect(GitHubWorkspaceValidator.slugifyProjectName("   ---   ") == "untitled-project")
        #expect(GitHubWorkspaceValidator.isValidProjectSlug("cs229-final-paper"))
        #expect(!GitHubWorkspaceValidator.isValidProjectSlug("../evil"))
        #expect(!GitHubWorkspaceValidator.isValidProjectSlug("-leading"))
        #expect(!GitHubWorkspaceValidator.isValidProjectSlug("UpperCase"))
        #expect(!GitHubWorkspaceValidator.isValidProjectSlug(""))
        #expect(!GitHubWorkspaceValidator.isValidProjectSlug(String(repeating: "a", count: 65)))

        // 3. Branch & commit SHA allowlists
        #expect(GitHubWorkspaceValidator.validatedBranchName("main") == "main")
        #expect(GitHubWorkspaceValidator.validatedBranchName("paper/draft-2") == "paper/draft-2")
        #expect(GitHubWorkspaceValidator.validatedBranchName("-evil") == nil)
        #expect(GitHubWorkspaceValidator.validatedBranchName("main..evil") == nil)
        #expect(GitHubWorkspaceValidator.validatedBranchName("main@{1}") == nil)
        #expect(GitHubWorkspaceValidator.validatedCommitSHA("a1b2c3d") == "a1b2c3d")
        #expect(GitHubWorkspaceValidator.validatedCommitSHA("abc") == nil)
        #expect(GitHubWorkspaceValidator.validatedCommitSHA("zzzzzzz") == nil)

        // 4. Remote URL allowlist in production mode
        let httpsParsed = GitHubWorkspaceValidator.parseAndValidateRemoteURL("https://github.com/octocat/research-papers")
        #expect(httpsParsed?.owner == "octocat")
        #expect(httpsParsed?.repo == "research-papers")
        #expect(httpsParsed?.normalizedURL == "https://github.com/octocat/research-papers.git")
        #expect(httpsParsed?.suggestedAuth == .personalAccessToken)

        let sshParsed = GitHubWorkspaceValidator.parseAndValidateRemoteURL("git@github.com:octocat/research-papers.git")
        #expect(sshParsed?.normalizedURL == "git@github.com:octocat/research-papers.git")
        #expect(sshParsed?.suggestedAuth == .sshKey)

        let shortParsed = GitHubWorkspaceValidator.parseAndValidateRemoteURL("octocat/research-papers")
        #expect(shortParsed?.normalizedURL == "https://github.com/octocat/research-papers.git")

        let dangerousRemotes = [
            "file:///etc/passwd",
            "/tmp/local.git",
            "ext::sh -c id",
            "fd::0",
            "http://github.com/octocat/papers.git",
            "https://user:secret@github.com/octocat/papers.git",
            "https://evil.com/octocat/papers.git",
            "octocat/../etc"
        ]
        for bad in dangerousRemotes {
            #expect(GitHubWorkspaceValidator.parseAndValidateRemoteURL(bad) == nil, "Expected remote URL to be rejected: \(bad)")
        }

        // 5. Token redaction & .gitignore generation
        let redacted = GitHubWorkspaceValidator.redactSensitiveToken(
            "fatal: could not read from https://ghp_supersecret123@github.com/a/b.git token ghp_supersecret123",
            token: "ghp_supersecret123"
        )
        #expect(!redacted.contains("ghp_supersecret123"))
        #expect(redacted.contains("[REDACTED]"))

        let ignoreNoPDF = GitHubWorkspaceValidator.laTeXGitIgnore(includePDFs: false)
        #expect(ignoreNoPDF.contains("*.aux"))
        #expect(ignoreNoPDF.contains("*.pdf"))
        let ignoreWithPDF = GitHubWorkspaceValidator.laTeXGitIgnore(includePDFs: true)
        #expect(ignoreWithPDF.contains("*.aux"))
        #expect(!ignoreWithPDF.contains("*.pdf"))

        // 6. GitHubAPIService JSON parsing
        let userJSON = Data(#"{"login":"academic-dev","name":"Jane Scholar"}"#.utf8)
        let parsedUser = try GitHubAPIService.parseAuthenticatedUserJSON(userJSON)
        #expect(parsedUser.login == "academic-dev")
        #expect(parsedUser.name == "Jane Scholar")

        let reposJSON = Data(#"""
        [
          {
            "id": 42,
            "name": "latex-papers",
            "full_name": "academic-dev/latex-papers",
            "clone_url": "https://github.com/academic-dev/latex-papers.git",
            "ssh_url": "git@github.com:academic-dev/latex-papers.git",
            "default_branch": "main",
            "private": true,
            "updated_at": "2026-11-17T12:00:00Z",
            "owner": {"login": "academic-dev"}
          }
        ]
        """#.utf8)
        let parsedRepos = try GitHubAPIService.parseRepositoriesJSON(reposJSON)
        #expect(parsedRepos.count == 1)
        #expect(parsedRepos.first?.isPrivate == true)
        #expect(parsedRepos.first?.fullName == "academic-dev/latex-papers")

        // 7. InMemoryGitCredentialStore CRUD
        let memCreds = InMemoryGitCredentialStore(cliToken: "gho_cli_test")
        try memCreds.saveToken("ghp_abc", forAccount: "academic-dev/latex-papers")
        #expect(memCreds.loadToken(forAccount: "academic-dev/latex-papers") == "ghp_abc")
        #expect(memCreds.detectGitHubCLIToken() == "gho_cli_test")
        try memCreds.deleteToken(forAccount: "academic-dev/latex-papers")
        #expect(memCreds.loadToken(forAccount: "academic-dev/latex-papers") == nil)

        // 8. Git output parsers
        let porcelain = """
         M projects/paper-1/main.tex
        ?? projects/paper-1/figures/fig1.png
        UU projects/paper-1/references.bib
        """
        let changes = GitRepositoryService.parsePorcelainStatus(porcelain)
        #expect(changes.count == 3)
        #expect(changes[0].status == "M")
        #expect(changes[1].status == "A")
        #expect(changes[2].status == "U")

        let logSample = "\u{1e}0123456789abcdef0123456789abcdef01234567\u{1f}0123456\u{1f}Jane\u{1f}1763389500\u{1f}Update Paper — 2026-11-17\nprojects/paper-1/main.tex\n"
        let parsedLog = GitRepositoryService.parseGitLogOutput(logSample, unpushedSHAs: ["0123456789abcdef0123456789abcdef01234567"])
        #expect(parsedLog.count == 1)
        #expect(parsedLog[0].shortHash == "0123456")
        #expect(parsedLog[0].isPushed == false)
        #expect(parsedLog[0].changedFiles == ["projects/paper-1/main.tex"])
    }

    @Test func gitRepositoryServiceSecurityAndGuards() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPGitSec-\(UUID().uuidString)", isDirectory: true)
        let reposRoot = tempRoot.appendingPathComponent("Repos", isDirectory: true)
        let repoDir = reposRoot.appendingPathComponent("local-test", isDirectory: true)
        let projectDir = repoDir.appendingPathComponent("projects/demo-paper", isDirectory: true)
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let outsideSecret = tempRoot.appendingPathComponent("secret.txt")
        try "SECRET".write(to: outsideSecret, atomically: true, encoding: .utf8)

        let prodService = GitRepositoryService(
            repositoriesRootDirectory: reposRoot,
            credentialStore: InMemoryGitCredentialStore()
        )
        // Production service refuses local/file remotes
        #expect(await prodService.parseRemoteURL("file:///tmp/repo.git") == nil)
        #expect(await prodService.parseRemoteURL("/tmp/repo.git") == nil)

        let connection = GitHubRepoConnection(
            owner: "local",
            repoName: "test",
            remoteURLString: tempRoot.appendingPathComponent("bare.git").path,
            branch: "main",
            authMethod: .sshKey,
            localFolderName: "local-test"
        )
        let proj = AcademicProjectDescriptor(slug: "demo-paper", displayName: "Demo Paper")

        // 1. Symlink inside project blocks commitProjectChanges before staging
        let symInProject = projectDir.appendingPathComponent("escape.tex")
        try FileManager.default.createSymbolicLink(at: symInProject, withDestinationURL: outsideSecret)
        do {
            _ = try await prodService.commitProjectChanges(
                in: repoDir,
                connection: connection,
                project: proj,
                message: "Attempt symlink",
                pushAfterCommit: false,
                token: nil
            )
            Issue.record("Expected securityViolation for symlink inside project")
        } catch let err as GitStorageError {
            if case .securityViolation = err {
                // Expected
            } else {
                Issue.record("Unexpected error: \(err)")
            }
        }
        try? FileManager.default.removeItem(at: symInProject)

        // 2. Oversized file (> 50 MB) is blocked before git add
        let hugeFile = projectDir.appendingPathComponent("huge-dataset.bin")
        FileManager.default.createFile(atPath: hugeFile.path, contents: nil)
        let fh = try FileHandle(forWritingTo: hugeFile)
        try fh.truncate(atOffset: 51 * 1024 * 1024)
        try fh.close()
        do {
            _ = try await prodService.commitProjectChanges(
                in: repoDir,
                connection: connection,
                project: proj,
                message: "Attempt oversized file",
                pushAfterCommit: false,
                token: nil
            )
            Issue.record("Expected fileSizeExceedsGitHubLimit error")
        } catch let err as GitStorageError {
            if case .fileSizeExceedsGitHubLimit = err {
                // Expected
            } else {
                Issue.record("Unexpected error: \(err)")
            }
        }
        try? FileManager.default.removeItem(at: hugeFile)

        // 3. Import loose .tex file rejects path traversal and symlinks
        let linkTeX = repoDir.appendingPathComponent("link-paper.tex")
        try FileManager.default.createSymbolicLink(at: linkTeX, withDestinationURL: outsideSecret)
        await #expect(throws: GitStorageError.self) {
            _ = try await prodService.importLooseTeXFileIntoProject(
                in: repoDir,
                connection: connection,
                relativeTeXPath: "../secret.txt",
                displayName: "Bad",
                token: nil
            )
        }
        await #expect(throws: GitStorageError.self) {
            _ = try await prodService.importLooseTeXFileIntoProject(
                in: repoDir,
                connection: connection,
                relativeTeXPath: "link-paper.tex",
                displayName: "Bad Link",
                token: nil
            )
        }
    }

    @Test @MainActor func gitHubMultiProjectEndToEndWorkflowWithOfflineBareRepo() async throws {
        guard let gitBin = GitRepositoryService.locateGitBinary() else {
            Issue.record("git binary not found on macOS runner")
            return
        }

        func runRawGit(_ args: [String], in dir: URL) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: gitBin)
            p.currentDirectoryURL = dir
            p.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["GIT_TERMINAL_PROMPT"] = "0"
            env["GIT_AUTHOR_NAME"] = "Test Collaborator"
            env["GIT_AUTHOR_EMAIL"] = "collab@example.com"
            env["GIT_COMMITTER_NAME"] = "Test Collaborator"
            env["GIT_COMMITTER_EMAIL"] = "collab@example.com"
            p.environment = env
            let errPipe = Pipe()
            p.standardOutput = Pipe()
            p.standardError = errPipe
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 {
                let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                throw GitStorageError.commandFailed("git \(args.joined(separator: " ")) failed: \(err)")
            }
        }

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPGitE2E-\(UUID().uuidString)", isDirectory: true)
        let bareRepoURL = tempRoot.appendingPathComponent("academic-remote.git", isDirectory: true)
        let seedCloneURL = tempRoot.appendingPathComponent("seed-clone", isDirectory: true)
        let collabCloneURL = tempRoot.appendingPathComponent("collab-clone", isDirectory: true)
        let appReposRoot = tempRoot.appendingPathComponent("AppRepositories", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        let tempFigs = tempRoot.appendingPathComponent("TempFigs", isDirectory: true)

        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPGitE2E.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        // Seed bare remote with an initial commit & loose legacy .tex file on `main`
        try runRawGit(["init", "--bare", "-b", "main", bareRepoURL.path], in: tempRoot)
        try runRawGit(["clone", bareRepoURL.path, seedCloneURL.path], in: tempRoot)
        try runRawGit(["checkout", "-B", "main"], in: seedCloneURL)
        try "# Academic Repo\n".write(to: seedCloneURL.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        try "\\documentclass{article}\n\\begin{document}\nLegacy existing paper.\n\\end{document}\n"
            .write(to: seedCloneURL.appendingPathComponent("legacy-notes.tex"), atomically: true, encoding: .utf8)
        try runRawGit(["add", "README.md", "legacy-notes.tex"], in: seedCloneURL)
        try runRawGit(["commit", "-m", "Initial remote setup"], in: seedCloneURL)
        try runRawGit(["push", "-u", "origin", "main"], in: seedCloneURL)

        let gitService = GitRepositoryService(
            repositoriesRootDirectory: appReposRoot,
            credentialStore: InMemoryGitCredentialStore(),
            allowLocalTestBareRemotes: true
        )
        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.defaultTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            tempFiguresDirectory: tempFigs,
            compileOnInit: false,
            gitRepositoryService: gitService,
            gitCredentialStore: InMemoryGitCredentialStore()
        )
        vm.autoCompileEnabled = false

        // 1. Connect bare remote repository & verify loose .tex discovery
        await vm.connectGitHubRepository(
            remoteURL: bareRepoURL.path,
            branch: "main",
            authMethod: .sshKey,
            autoPushOnSave: true,
            includePDFsInCommits: false
        )
        #expect(vm.activeRepo != nil)
        #expect(vm.looseRepoTeXFiles == ["legacy-notes.tex"])
        if let activeRepo = vm.activeRepo {
            let localRepoURL = try await gitService.localRepositoryURL(for: activeRepo)
            #expect(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent(".gitignore").path))
            #expect(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent(".latexap-workspace.json").path))
        }

        // 2. Import loose .tex file into structured multi-project layout
        await vm.importExistingTeXFileAsProject(relativeTeXPath: "legacy-notes.tex", displayName: "Legacy Notes")
        #expect(vm.repoProjects.contains(where: { $0.slug == "legacy-notes" }))
        #expect(vm.sourceText.contains("Legacy existing paper."))

        // 3. Create two distinct academic projects inside the single repository
        await vm.createProjectInActiveRepo(displayName: "CS229 Final Paper")
        let projectA = vm.activeProject
        #expect(projectA?.slug == "cs229-final-paper")

        await vm.createProjectInActiveRepo(displayName: "Phys 101 Lab")
        let projectB = vm.activeProject
        #expect(projectB?.slug == "phys-101-lab")
        #expect(vm.repoProjects.count == 3)

        // 4. Switch back to Project A, edit TeX + BibTeX, verify dirty flag & default commit message
        await vm.openProjectFromActiveRepo(projectA!)
        #expect(!vm.hasUnsavedBufferEdits)
        vm.sourceText = "\\documentclass{article}\n\\begin{document}\nTheorem 1 initial draft.\n\\end{document}\n"
        vm.managedBibContent = "@article{lecun2015, author={LeCun, Y.}, title={Deep Learning}, year={2015}}"
        #expect(vm.hasUnsavedBufferEdits)

        await vm.saveAndCommitCurrentProject()
        #expect(!vm.hasUnsavedBufferEdits)
        #expect(vm.lastCommitSummary?.hasPrefix("Update CS229 Final Paper — ") == true)
        #expect(!vm.isInGitConflictState)

        // Repeated save with no edits must NOT create spurious metadata-only commits (#69 Item 1)
        let countAfterFirstSave = vm.projectCommitHistory.count
        await vm.saveAndCommitCurrentProject()
        #expect(vm.projectCommitHistory.count == countAfterFirstSave)
        #expect(vm.repoStatusMessage == "No changes to commit in CS229 Final Paper.")

        // Project B history must remain isolated from Project A's update commit
        if let projB = projectB, let repo = vm.activeRepo {
            let repoURL = try await gitService.localRepositoryURL(for: repo)
            let bHistory = try await gitService.projectHistory(in: repoURL, projectRelativePath: projB.relativePath)
            #expect(bHistory.count == 1)
            #expect(bHistory.first?.message == "Initialize Phys 101 Lab")
        }

        // 5. Save with custom commit message, inspect history/diff, and non-destructively restore
        vm.sourceText = "\\documentclass{article}\n\\begin{document}\nTheorem 2 revised proof.\n\\end{document}\n"
        await vm.saveAndCommitCurrentProject(customMessage: "Draft: Added Theorem 2 proof", pushImmediately: true)
        #expect(vm.projectCommitHistory.first?.message == "Draft: Added Theorem 2 proof")
        #expect(vm.projectCommitHistory.first?.isPushed == true)

        if let latest = vm.projectCommitHistory.first,
           vm.projectCommitHistory.count >= 2 {
            let previous = vm.projectCommitHistory[1]
            let diff = await vm.previewDiffAtCommit(latest)
            #expect(diff.contains("Theorem 2 revised proof."))
            let oldText = await vm.previewFileAtCommit(previous, relativeFilePath: "\(projectA!.relativePath)/main.tex")
            #expect(oldText?.contains("Theorem 1 initial draft.") == true)

            // Non-destructive restore creates a forward commit restoring Theorem 1
            await vm.restoreProjectToCommit(previous)
            #expect(vm.sourceText.contains("Theorem 1 initial draft."))
            #expect(vm.projectCommitHistory.first?.message.hasPrefix("Restore CS229 Final Paper") == true)
        }

        // 6. Simulate real remote conflict from collaborator clone & resolve cleanly keeping both versions
        try runRawGit(["clone", bareRepoURL.path, collabCloneURL.path], in: tempRoot)
        try runRawGit(["checkout", "main"], in: collabCloneURL)
        let collabMainTeX = collabCloneURL.appendingPathComponent("projects/cs229-final-paper/main.tex")
        try "\\documentclass{article}\n\\begin{document}\nRemote collaborator proof version.\n\\end{document}\n"
            .write(to: collabMainTeX, atomically: true, encoding: .utf8)
        try runRawGit(["add", "projects/cs229-final-paper/main.tex"], in: collabCloneURL)
        try runRawGit(["commit", "-m", "Collaborator edit on CS229"], in: collabCloneURL)
        try runRawGit(["push", "origin", "main"], in: collabCloneURL)

        vm.sourceText = "\\documentclass{article}\n\\begin{document}\nLocal unpushed proof version.\n\\end{document}\n"
        await vm.saveAndCommitCurrentProject(customMessage: "Local conflicting draft", pushImmediately: true)
        #expect(vm.isInGitConflictState)
        if case .conflict(let files, _) = vm.gitSyncState {
            #expect(files.contains("projects/cs229-final-paper/main.tex"))
        } else {
            Issue.record("Expected conflict state after divergent collaborator push")
        }
        // Working copy stays free of conflict markers while conflict banner awaits user choice
        #expect(!vm.sourceText.contains("<<<<<<<"))

        await vm.resolveConflictKeepBoth()
        #expect(!vm.isInGitConflictState)
        #expect(vm.sourceText.contains("Local unpushed proof version."))
        if let activeRepo = vm.activeRepo {
            let localRepoURL = try await gitService.localRepositoryURL(for: activeRepo)
            let remoteBackupURL = localRepoURL.appendingPathComponent("projects/cs229-final-paper/main-remote.tex")
            #expect(FileManager.default.fileExists(atPath: remoteBackupURL.path))
            let backupText = try String(contentsOf: remoteBackupURL, encoding: .utf8)
            #expect(backupText.contains("Remote collaborator proof version."))
        }

        // 7. Update repo settings & verify compiled PDF is staged and committed when includePDFsInCommits == true
        await vm.updateActiveRepoSettings(autoPushOnSave: false, includePDFsInCommits: true)
        #expect(vm.activeRepo?.autoPushOnSave == false)
        #expect(vm.commitPushImmediately == false)
        if TectonicService.locateTectonicBinary() != nil, let activeRepo = vm.activeRepo {
            let localRepoURL = try await gitService.localRepositoryURL(for: activeRepo)
            let pdfInProject = localRepoURL.appendingPathComponent("projects/cs229-final-paper/main.pdf")
            #expect(FileManager.default.fileExists(atPath: pdfInProject.path))
            #expect(vm.pendingProjectChanges.contains(where: { $0.relativePath == "projects/cs229-final-paper/main.pdf" }))
        }

        if let physLab = projectB {
            await vm.deleteProjectFromActiveRepo(physLab)
            #expect(!vm.repoProjects.contains(where: { $0.slug == "phys-101-lab" }))
        }

        // 8. Large (>64 KB) commit diff does not deadlock pipe reader (#68 Item 2)
        let bigLine = String(repeating: "A", count: 85_000)
        vm.sourceText = "\\documentclass{article}\n\\begin{document}\nTheorem 3 PDF commit check.\n%\(bigLine)\n\\end{document}\n"
        await vm.saveAndCommitCurrentProject(customMessage: "Large diff pipe test", pushImmediately: true)
        if let bigCommit = vm.projectCommitHistory.first {
            let bigDiff = await vm.previewDiffAtCommit(bigCommit)
            #expect(bigDiff.count > 70_000)
            if TectonicService.locateTectonicBinary() != nil {
                #expect(bigCommit.changedFiles.contains("projects/cs229-final-paper/main.pdf"))
            }
        }

        // 9. Paper Setup Wizard & disconnectRepo clear activeProject and currentFileURL (#69 Item 2)
        vm.applyPaperSetupWizard(PaperSetupConfig(templateId: "apa7-student", title: "Fresh Wizard Paper"))
        #expect(vm.activeProject == nil)
        #expect(vm.currentFileURL == nil)
        #expect(!vm.hasUnsavedBufferEdits)

        if let repo = vm.activeRepo {
            vm.disconnectRepo(repo, deleteLocalClone: false)
            #expect(vm.activeRepo == nil)
            #expect(vm.activeProject == nil)
            #expect(vm.currentFileURL == nil)
        }
    }

    @Test @MainActor func gitHubPhase3SecurityAndCodeReviewRegressions() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPGitP3Sec-\(UUID().uuidString)", isDirectory: true)
        let reposRoot = tempRoot.appendingPathComponent("Repos", isDirectory: true)
        let repoDir = reposRoot.appendingPathComponent("attacker-malicious", isDirectory: true)
        let projectsDir = repoDir.appendingPathComponent("projects", isDirectory: true)
        let projDir = projectsDir.appendingPathComponent("evil-paper", isDirectory: true)
        let outsideDir = tempRoot.appendingPathComponent("Outside", isDirectory: true)
        let tempFigs = tempRoot.appendingPathComponent("TempFigs", isDirectory: true)
        let tempFigsSubdir = tempFigs.appendingPathComponent("nested", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)

        try FileManager.default.createDirectory(at: projDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tempFigs, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPGitP3Sec.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        // 1. Port guard rejects non-443 ports on HTTPS GitHub URLs
        #expect(GitHubWorkspaceValidator.parseAndValidateRemoteURL("https://github.com:8443/octocat/repo.git") == nil)
        #expect(GitHubWorkspaceValidator.parseAndValidateRemoteURL("https://github.com:443/octocat/repo.git") != nil)
        #expect(GitHubWorkspaceValidator.validatedProjectRelativeFile("../../.ssh/authorized_keys", allowedExtensions: ["tex"]) == nil)
        #expect(GitHubWorkspaceValidator.validatedProjectRelativeFile(".git/config", allowedExtensions: nil) == nil)
        #expect(GitHubWorkspaceValidator.validatedProjectRelativeFile("chapters/sec1.tex", allowedExtensions: ["tex"]) == "chapters/sec1.tex")

        let outsideFile = outsideDir.appendingPathComponent("secret.tex")
        try "TOP_SECRET_DATA".write(to: outsideFile, atomically: true, encoding: .utf8)

        let service = GitRepositoryService(
            repositoriesRootDirectory: reposRoot,
            credentialStore: InMemoryGitCredentialStore(),
            allowLocalTestBareRemotes: true
        )

        // 2. Crafted .latexap-workspace.json with mainTexFile/bibFile traversal is filtered out by discoverProjects
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let craftedProj = AcademicProjectDescriptor(
            slug: "evil-paper",
            displayName: "Evil Paper",
            relativePath: "projects/evil-paper",
            mainTexFile: "../../../Outside/secret.tex",
            bibFile: "../../.git/hooks/post-checkout"
        )
        let craftedManifest = GitHubWorkspaceManifest(
            schemaVersion: 1,
            repoFullName: "attacker/malicious",
            defaultBranch: "main",
            projects: [craftedProj]
        )
        try encoder.encode(craftedManifest).write(to: repoDir.appendingPathComponent(".latexap-workspace.json"))
        try encoder.encode(craftedProj).write(to: projDir.appendingPathComponent("project.json"))

        let discovery = try await service.discoverProjects(in: repoDir, defaultBranch: "main", repoFullName: "attacker/malicious")
        #expect(discovery.manifest.projects.isEmpty)

        // 3. ViewModel refuses to open OR overwrite via crafted AcademicProjectDescriptor
        let conn = GitHubRepoConnection(
            owner: "attacker",
            repoName: "malicious",
            remoteURLString: tempRoot.appendingPathComponent("bare.git").path,
            branch: "main",
            authMethod: .sshKey,
            localFolderName: "attacker-malicious"
        )
        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.defaultTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            tempFiguresDirectory: tempFigs,
            compileOnInit: false,
            gitRepositoryService: service,
            gitCredentialStore: InMemoryGitCredentialStore()
        )
        vm.autoCompileEnabled = false
        vm.activeRepo = conn

        await vm.openProjectFromActiveRepo(craftedProj)
        #expect(vm.activeProject == nil)
        #expect(!vm.sourceText.contains("TOP_SECRET_DATA"))

        vm.activeProject = craftedProj
        vm.sourceText = "OVERWRITTEN"
        await vm.saveAndCommitCurrentProject()
        #expect(try String(contentsOf: outsideFile, encoding: .utf8) == "TOP_SECRET_DATA")

        // 4. Symlinked figures/nested directory inside tempFiguresDir is blocked during createProject(copyFiguresFrom:)
        try FileManager.default.createSymbolicLink(at: tempFigsSubdir, withDestinationURL: outsideDir)
        let outsideImg = outsideDir.appendingPathComponent("secret.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: outsideImg)

        let cleanRepoDir = reposRoot.appendingPathComponent("clean-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: cleanRepoDir, withIntermediateDirectories: true)
        let initGit = { (args: [String]) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: GitRepositoryService.locateGitBinary()!)
            p.currentDirectoryURL = cleanRepoDir
            p.arguments = args
            try p.run()
            p.waitUntilExit()
        }
        try initGit(["init", "-b", "main"])

        let cleanConn = GitHubRepoConnection(
            owner: "local",
            repoName: "clean",
            remoteURLString: tempRoot.appendingPathComponent("clean-bare.git").path,
            branch: "main",
            authMethod: .sshKey,
            localFolderName: "clean-repo",
            autoPushOnSave: false
        )
        let created = try await service.createProject(
            in: cleanRepoDir,
            connection: cleanConn,
            displayName: "Safe Paper",
            mainContent: "\\documentclass{article}\n\\begin{document}\n\\includegraphics{figures/nested/secret.png}\n\\end{document}\n",
            copyFiguresFrom: tempFigs,
            token: nil
        )
        let copiedPath = cleanRepoDir.appendingPathComponent("\(created.project.relativePath)/figures/nested/secret.png")
        #expect(!FileManager.default.fileExists(atPath: copiedPath.path))

        // 5. Symlinked projects/ directory throws securityViolation on discoverProjects
        let symRepoDir = reposRoot.appendingPathComponent("sym-projects-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: symRepoDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: symRepoDir.appendingPathComponent("projects"), withDestinationURL: outsideDir)
        await #expect(throws: GitStorageError.self) {
            _ = try await service.discoverProjects(in: symRepoDir)
        }
    }

    @Test @MainActor func gitHubBackgroundSyncAndDataSafetyGuards() async throws {
        guard let gitBin = GitRepositoryService.locateGitBinary() else {
            return
        }

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPBackgroundSync-\(UUID().uuidString)", isDirectory: true)
        let bareRemote = tempRoot.appendingPathComponent("remote.git", isDirectory: true)
        let collabClone = tempRoot.appendingPathComponent("collab", isDirectory: true)
        let reposRoot = tempRoot.appendingPathComponent("Repos", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        let tempFigs = tempRoot.appendingPathComponent("TempFigs", isDirectory: true)
        try FileManager.default.createDirectory(at: bareRemote, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: reposRoot, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPBackgroundSync.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        func runGit(_ args: [String], in dir: URL) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: gitBin)
            p.currentDirectoryURL = dir
            p.arguments = args
            try p.run()
            p.waitUntilExit()
            #expect(p.terminationStatus == 0, "git \(args.joined(separator: " ")) failed")
        }

        try runGit(["init", "--bare", "-b", "main"], in: bareRemote)

        let gitService = GitRepositoryService(
            repositoriesRootDirectory: reposRoot,
            credentialStore: InMemoryGitCredentialStore(),
            allowLocalTestBareRemotes: true
        )
        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.defaultTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            tempFiguresDirectory: tempFigs,
            compileOnInit: false,
            gitRepositoryService: gitService,
            gitCredentialStore: InMemoryGitCredentialStore()
        )
        vm.autoCompileEnabled = false

        await vm.connectGitHubRepository(
            remoteURL: bareRemote.path,
            branch: "main",
            authMethod: .sshKey,
            token: nil,
            autoPushOnSave: true,
            includePDFsInCommits: false
        )
        let initialTemplate = LaTeXTemplate(
            id: "sync-test",
            name: "Sync Test",
            subtitle: "Sync test template",
            icon: "doc",
            category: "Test",
            content: "\\documentclass{article}\n\\begin{document}\nLine 1: Intro\n\nLine 2: Body\n\nLine 3: Conclusion\n\\end{document}\n"
        )
        await vm.createProjectInActiveRepo(
            displayName: "Sync Paper",
            customSlug: "sync-paper",
            template: initialTemplate,
            importCurrentDocument: false
        )
        #expect(vm.activeProject?.slug == "sync-paper")
        #expect(!vm.hasUnsavedBufferEdits)

        // Clone a collaborator working copy from the bare remote
        try runGit(["clone", "--branch", "main", bareRemote.path, collabClone.path], in: tempRoot)
        try runGit(["config", "user.name", "Collaborator"], in: collabClone)
        try runGit(["config", "user.email", "collab@example.com"], in: collabClone)

        let collabMain = collabClone.appendingPathComponent("projects/sync-paper/main.tex")
        let collabBib = collabClone.appendingPathComponent("projects/sync-paper/references.bib")

        // 1. Collaborator pushes an update while LaTeXaP is clean -> background fetch auto fast-forwards & reloads
        try "\\documentclass{article}\n\\begin{document}\nLine 1: Intro updated by collaborator\n\nLine 2: Body\n\nLine 3: Conclusion\n\\end{document}\n"
            .write(to: collabMain, atomically: true, encoding: .utf8)
        try runGit(["add", "projects/sync-paper/main.tex"], in: collabClone)
        try runGit(["commit", "-m", "Collab intro update"], in: collabClone)
        try runGit(["push", "origin", "main"], in: collabClone)

        await vm.checkForRemoteUpdates(force: true)
        #expect(vm.remoteBehindCommitCount == 0)
        #expect(vm.sourceText.contains("Intro updated by collaborator"))
        #expect(!vm.hasUnsavedBufferEdits)

        // 2. Collaborator pushes another update while user has UNSAVED edits -> background fetch does NOT overwrite buffer, sets behindCount == 1
        vm.sourceText = "\\documentclass{article}\n\\begin{document}\nLine 1: Intro updated by collaborator\n\nLine 2: Body\n\nLine 3: Unsaved local conclusion\n\\end{document}\n"
        #expect(vm.hasUnsavedBufferEdits)

        try "\\documentclass{article}\n\\begin{document}\nLine 1: Second collaborator intro edit\n\nLine 2: Body\n\nLine 3: Conclusion\n\\end{document}\n"
            .write(to: collabMain, atomically: true, encoding: .utf8)
        try runGit(["add", "projects/sync-paper/main.tex"], in: collabClone)
        try runGit(["commit", "-m", "Second collab intro edit"], in: collabClone)
        try runGit(["push", "origin", "main"], in: collabClone)

        await vm.checkForRemoteUpdates(force: true)
        #expect(vm.remoteBehindCommitCount == 1)
        #expect(vm.sourceText.contains("Unsaved local conclusion"))
        #expect(vm.hasUnsavedBufferEdits)

        // 3. Manual Sync while dirty preserves unsaved local edits via --autostash AND merges remote edit
        await vm.syncActiveRepository()
        #expect(vm.remoteBehindCommitCount == 0)
        #expect(vm.sourceText.contains("Second collaborator intro edit"))
        #expect(vm.sourceText.contains("Unsaved local conclusion"))
        #expect(vm.hasUnsavedBufferEdits)

        // Commit the preserved local edit so both clones are aligned
        await vm.saveAndCommitCurrentProject(customMessage: "Commit preserved local conclusion", pushImmediately: true)
        #expect(!vm.hasUnsavedBufferEdits)

        // 4. Collaborator pushes a references.bib update; user edits main.tex and presses Save & Commit ->
        // pushWithRebaseRecovery merges cleanly and ViewModel reloads managedBibContent from disk
        try runGit(["pull", "--rebase", "origin", "main"], in: collabClone)
        try "@article{collab2026,\n  author = {Collab, A.},\n  title = {Remote Bib Entry},\n  year = {2026}\n}\n"
            .write(to: collabBib, atomically: true, encoding: .utf8)
        try runGit(["add", "projects/sync-paper/references.bib"], in: collabClone)
        try runGit(["commit", "-m", "Add remote bib entry"], in: collabClone)
        try runGit(["push", "origin", "main"], in: collabClone)

        vm.sourceText = vm.sourceText.replacingOccurrences(of: "Line 2: Body", with: "Line 2: Updated body before rebase")
        await vm.saveAndCommitCurrentProject(customMessage: "Local body edit", pushImmediately: true)
        #expect(!vm.isInGitConflictState)
        #expect(vm.sourceText.contains("Updated body before rebase"))
        #expect(vm.managedBibContent.contains("collab2026"))
        #expect(!vm.hasUnsavedBufferEdits)
    }

    @Test @MainActor func editorThemesPalettesAndPersistence() throws {
        // 1. Verify all 8 editor themes provide distinct, valid palettes and light/dark classifications
        #expect(EditorTheme.allCases.count == 8)
        #expect(EditorTheme.lightThemes == [.studioLight, .solarizedLight, .sepiaPaper])
        #expect(EditorTheme.darkThemes == [.studioDark, .dracula, .monokai, .nord, .solarizedDark])

        for theme in EditorTheme.allCases {
            let palette = EditorColorPalette.palette(for: theme)
            #expect(palette.isLight == theme.isLight)
            #expect(!theme.displayName.isEmpty)
            #expect(!theme.shortName.isEmpty)
            #expect(!theme.iconName.isEmpty)

            // Verify syntax highlighter applies theme palette without error
            let storage = NSTextStorage(string: "\\ExplSyntaxOn\n\\cs_new:Npn \\my_fn:n #1 { $x+1$ } % comment\n\\begin{equation}\n\\end{equation}")
            LaTeXSyntaxHighlighter.shared.highlight(
                textStorage: storage,
                fontSize: 13.5,
                fontName: "",
                theme: theme,
                lightBackground: theme.isLight
            )
            let appliedFg = storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
            #expect(appliedFg == palette.expl3CommandColor)
        }

        // 2. Verify DocumentViewModel persistence and two-way sync with useLightEditorBackground
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPThemeTests-\(UUID().uuidString)", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPThemeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        #expect(vm.editorTheme == .studioLight)
        #expect(vm.useLightEditorBackground == true)

        vm.editorTheme = .dracula
        #expect(vm.useLightEditorBackground == false)

        vm.editorTheme = .sepiaPaper
        #expect(vm.useLightEditorBackground == true)

        vm.editorTheme = .nord
        #expect(vm.useLightEditorBackground == false)

        let vmReloaded = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        #expect(vmReloaded.editorTheme == .nord)
        #expect(vmReloaded.useLightEditorBackground == false)

        // Toggling useLightEditorBackground directly switches between light/dark default themes
        vmReloaded.useLightEditorBackground = true
        #expect(vmReloaded.editorTheme == .studioLight)
        vmReloaded.useLightEditorBackground = false
        #expect(vmReloaded.editorTheme == .studioDark)
    }

    @Test @MainActor func bibliographyEntryCRUDAndEditorBufferTarget() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPBibCRUDTests-\(UUID().uuidString)", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPBibCRUDTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )

        #expect(vm.activeEditorTarget == .tex)
        vm.activeEditorTarget = .bib
        #expect(vm.activeEditorTarget == .bib)

        // 1. Add a new BibTeX entry via structured CRUD
        let entry1 = BibliographyService.buildEntry(
            key: "knuth1984texbook",
            entryType: "book",
            title: "The TeXbook",
            author: "Donald E. Knuth",
            year: "1984",
            venue: "Addison-Wesley",
            doi: "10.5555/texbook"
        )
        let savedKey1 = vm.saveBibEntry(entry1)
        #expect(savedKey1 == "knuth1984texbook")
        #expect(vm.bibEntries.count == 1)
        #expect(vm.bibEntries.first?.title == "The TeXbook")
        #expect(vm.managedBibContent.contains("@book{knuth1984texbook,"))

        // 2. Duplicate the entry -> generates unique key knuth1984texbook2
        let duplicated = vm.duplicateBibEntry(key: "knuth1984texbook")
        #expect(duplicated?.key == "knuth1984texbook2")
        #expect(vm.bibEntries.count == 2)

        // 3. Edit the original entry (including renaming its key and changing fields)
        let editedEntry = BibliographyService.buildEntry(
            key: "knuth1986tex",
            entryType: "article",
            title: "TeX: The Program",
            author: "Donald E. Knuth",
            year: "1986",
            venue: "Computers & Typesetting",
            doi: ""
        )
        let updatedKey = vm.saveBibEntry(editedEntry, originalKey: "knuth1984texbook")
        #expect(updatedKey == "knuth1986tex")
        #expect(vm.bibEntries.count == 2)
        #expect(vm.bibEntries.contains(where: { $0.key == "knuth1986tex" && $0.title == "TeX: The Program" }))
        #expect(!vm.bibEntries.contains(where: { $0.key == "knuth1984texbook" }))

        // 4. Delete the duplicated entry
        let deleted = vm.deleteBibEntry(key: "knuth1984texbook2")
        #expect(deleted == true)
        #expect(vm.bibEntries.count == 1)
        #expect(vm.bibEntries.first?.key == "knuth1986tex")
    }

    @Test func tectonicIncrementalFastPassAndDraftOption() async {
        let baseDoc = #"""
        \documentclass[11pt]{article}
        \begin{document}
        \section{Intro}\label{sec:intro}
        Initial paragraph referencing Section~\ref{sec:intro}.
        \end{document}
        """#
        let drafted = TectonicService.applyDraftClassOption(to: baseDoc)
        #expect(drafted.contains("\\documentclass[draft,11pt]{article}"))
        #expect(drafted.components(separatedBy: "\n").count == baseDoc.components(separatedBy: "\n").count)

        let service = TectonicService()
        let first = await service.compile(source: baseDoc, parseSyncTeXImmediately: false)
        #expect(first.success)
        #expect(first.fastPass == false)
        #expect(first.pdfData != nil)
        #expect(first.synctexData == nil)
        #expect(first.synctexURL != nil)

        // Prose-only edit reuses intermediates via single-pass --only-cached --pass tex --reruns 0
        let proseEdit = baseDoc.replacingOccurrences(of: "Initial paragraph", with: "Revised fast-pass paragraph")
        let second = await service.compile(source: proseEdit, parseSyncTeXImmediately: false)
        #expect(second.success)
        #expect(second.fastPass == true)

        // Adding a new \label invalidates structure signature and triggers full multi-pass
        let structureEdit = proseEdit.replacingOccurrences(
            of: "Revised fast-pass paragraph",
            with: "\\subsection{Added}\\label{sec:added}\nRevised fast-pass paragraph"
        )
        let third = await service.compile(source: structureEdit, parseSyncTeXImmediately: false)
        #expect(third.success)
        #expect(third.fastPass == false)
    }

    @Test @MainActor func pdfPreviewZoomControlsDisableAutoScalesAndApplyScaleFactor() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPZoomTests-\(UUID().uuidString)", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPZoomTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )

        #expect(vm.pdfAutoScales == true)
        #expect(vm.pdfZoomScale == 1.0)

        let pdfDoc = PDFDocument()
        pdfDoc.insert(PDFPage(), at: 0)
        vm.pdfDocument = pdfDoc
        vm.pdfRevision = 1

        func makeContainer() -> PDFPreviewContainer {
            PDFPreviewContainer(
                pdfURL: nil,
                pdfDocument: vm.pdfDocument,
                pdfRevision: vm.pdfRevision,
                forwardSyncBox: Binding(get: { vm.forwardSyncBox }, set: { vm.forwardSyncBox = $0 }),
                zoomScale: Binding(get: { vm.pdfZoomScale }, set: { vm.pdfZoomScale = $0 }),
                autoScales: Binding(get: { vm.pdfAutoScales }, set: { vm.pdfAutoScales = $0 }),
                onBackwardSync: { _, _, _ in }
            )
        }

        let hosting = NSHostingView(rootView: makeContainer())
        hosting.frame = NSRect(x: 0, y: 0, width: 640, height: 800)
        hosting.layoutSubtreeIfNeeded()

        func findPDFView(in view: NSView) -> InteractivePDFView? {
            if let pdf = view as? InteractivePDFView { return pdf }
            for sub in view.subviews {
                if let found = findPDFView(in: sub) { return found }
            }
            return nil
        }

        let pdfView = try #require(findPDFView(in: hosting))
        #expect(pdfView.autoScales == true)

        // Zoom In disables autoScales and increases scaleFactor on the underlying PDFView
        let beforeZoomIn = vm.pdfZoomScale
        vm.zoomInPDF()
        #expect(vm.pdfAutoScales == false)
        #expect(abs(vm.pdfZoomScale - (beforeZoomIn + DocumentViewModel.pdfZoomStep)) < 0.01)

        hosting.rootView = makeContainer()
        hosting.layoutSubtreeIfNeeded()
        #expect(pdfView.autoScales == false)
        #expect(abs(pdfView.scaleFactor - vm.pdfZoomScale) < 0.01)

        // Zoom Out steps down and updates PDFView scaleFactor
        vm.zoomOutPDF()
        vm.zoomOutPDF()
        hosting.rootView = makeContainer()
        hosting.layoutSubtreeIfNeeded()
        #expect(pdfView.autoScales == false)
        #expect(abs(pdfView.scaleFactor - vm.pdfZoomScale) < 0.01)

        // Reset Zoom to Fit re-enables autoScales on PDFView
        vm.resetPDFZoomToFit()
        #expect(vm.pdfAutoScales == true)
        hosting.rootView = makeContainer()
        hosting.layoutSubtreeIfNeeded()
        #expect(pdfView.autoScales == true)

        // Bounds clamping
        for _ in 0..<40 { vm.zoomInPDF() }
        #expect(vm.pdfZoomScale == DocumentViewModel.maxPDFZoomScale)
        for _ in 0..<40 { vm.zoomOutPDF() }
        #expect(vm.pdfZoomScale == DocumentViewModel.minPDFZoomScale)
    }

    @Test @MainActor func includePDFsInCommitsStagesNonDraftPDFAndReadsBinaryHistorySnapshot() async throws {
        // 4-part dotted version comparison for v0.3.8.1
        #expect(UpdateCheckerService.isVersion("0.3.8.1", newerThan: "0.3.8") == true)
        #expect(UpdateCheckerService.isVersion("0.3.8", newerThan: "0.3.8.1") == false)
        #expect(UpdateCheckerService.isVersion("0.3.9", newerThan: "0.3.8.1") == true)

        guard let gitBin = GitRepositoryService.locateGitBinary() else { return }

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPPDFCommit-\(UUID().uuidString)", isDirectory: true)
        let bareRemote = tempRoot.appendingPathComponent("remote.git", isDirectory: true)
        let reposRoot = tempRoot.appendingPathComponent("Repos", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        let tempFigs = tempRoot.appendingPathComponent("TempFigures", isDirectory: true)
        for d in [bareRemote, reposRoot, fontsDir, tempFigs] {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        let suiteName = "LaTeXaPPDFCommit.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: gitBin)
        p.currentDirectoryURL = bareRemote
        p.arguments = ["init", "--bare", "-b", "main"]
        try p.run()
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)

        let gitService = GitRepositoryService(
            repositoriesRootDirectory: reposRoot,
            credentialStore: InMemoryGitCredentialStore(),
            allowLocalTestBareRemotes: true
        )
        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            tempFiguresDirectory: tempFigs,
            compileOnInit: false,
            gitRepositoryService: gitService,
            gitCredentialStore: InMemoryGitCredentialStore()
        )
        // Pause auto-compile and turn ON fastDraftMode to verify ⌘S still compiles a non-draft PDF
        vm.autoCompileEnabled = false
        vm.fastDraftModeEnabled = true

        await vm.connectGitHubRepository(
            remoteURL: bareRemote.path,
            branch: "main",
            authMethod: .sshKey,
            token: nil,
            autoPushOnSave: true,
            includePDFsInCommits: true
        )
        await vm.createProjectInActiveRepo(
            displayName: "PDF Sync Paper",
            template: LaTeXCatalog.blankTemplate
        )

        vm.sourceText = """
        \\documentclass{article}
        \\begin{document}
        Hello committed PDF snapshot!
        \\end{document}
        """
        await vm.saveAndCommitCurrentProject()

        let activeProject = try #require(vm.activeProject)
        let latestCommit = try #require(vm.projectCommitHistory.first)
        let pdfRelPath = "\(activeProject.relativePath)/main.pdf"
        #expect(latestCommit.changedFiles.contains(pdfRelPath))

        let committedPDFData = try #require(await vm.previewFileDataAtCommit(latestCommit, relativeFilePath: pdfRelPath))
        #expect(!committedPDFData.isEmpty)
        let parsedPDF = try #require(PDFDocument(data: committedPDFData))
        #expect(parsedPDF.pageCount == 1)

        // Passive recompile + Save & Sync with zero edits must NOT create a spurious PDF-timestamp commit
        let commitCountBeforeNoOp = vm.projectCommitHistory.count
        await vm.compileNow(forceFull: true)
        await vm.saveAndCommitCurrentProject()
        #expect(vm.projectCommitHistory.count == commitCountBeforeNoOp)
    }

    @Test @MainActor func officeRibbonToolbarTabsAndCollapsibleLayout() throws {
        #expect(WorkspaceRibbonTab.allCases.map(\.rawValue) == [
            "Home", "Insert", "Design", "Review & GitHub", "View"
        ])

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPRibbonTests-\(UUID().uuidString)", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPRibbonTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )

        var activeTab: WorkspaceRibbonTab = .home
        var collapsed = false
        var fontPopover = false
        var budgetPopover = false

        for tab in WorkspaceRibbonTab.allCases {
            activeTab = tab
            let ribbon = RibbonToolbarView(
                viewModel: vm,
                selectedTab: Binding(get: { activeTab }, set: { activeTab = $0 }),
                isCollapsed: Binding(get: { collapsed }, set: { collapsed = $0 }),
                showEditorFontPopover: Binding(get: { fontPopover }, set: { fontPopover = $0 }),
                showPaperBudgetPopover: Binding(get: { budgetPopover }, set: { budgetPopover = $0 }),
                onOpenPaperWizard: {},
                onExportSubmissionBundle: {}
            )
            let hosting = NSHostingView(rootView: ribbon)
            hosting.frame = NSRect(x: 0, y: 0, width: 1200, height: 110)
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.height > 60)
        }

        collapsed = true
        let collapsedRibbon = RibbonToolbarView(
            viewModel: vm,
            selectedTab: Binding(get: { activeTab }, set: { activeTab = $0 }),
            isCollapsed: Binding(get: { collapsed }, set: { collapsed = $0 }),
            showEditorFontPopover: Binding(get: { fontPopover }, set: { fontPopover = $0 }),
            showPaperBudgetPopover: Binding(get: { budgetPopover }, set: { budgetPopover = $0 }),
            onOpenPaperWizard: {},
            onExportSubmissionBundle: {}
        )
        let collapsedHosting = NSHostingView(rootView: collapsedRibbon)
        collapsedHosting.frame = NSRect(x: 0, y: 0, width: 1200, height: 40)
        collapsedHosting.layoutSubtreeIfNeeded()
        #expect(collapsedHosting.fittingSize.height < 45)
    }

    @Test func editorFindAndReplaceLiteralWholeWordAndRegex() throws {
        let sample = #"""
        \section{Introduction}
        \subsection{Background}
        \section*{Acknowledgements}
        The colour model uses Colour metrics and colourful plots.
        Value x = 1 and x = 2.
        """#

        // 1. Case-insensitive vs case-sensitive
        let ciMatches = try EditorFindReplaceService.findMatches(
            in: sample,
            query: "colour",
            options: EditorFindOptions(caseSensitive: false, wholeWord: false, useRegex: false)
        ).get()
        #expect(ciMatches.count == 3) // colour, Colour, colourful

        let csWholeMatches = try EditorFindReplaceService.findMatches(
            in: sample,
            query: "colour",
            options: EditorFindOptions(caseSensitive: true, wholeWord: true, useRegex: false)
        ).get()
        #expect(csWholeMatches.count == 1)
        #expect(csWholeMatches[0].matchedText == "colour")
        #expect(csWholeMatches[0].line == 4)

        // 2. LaTeX command whole-word boundary: `\section` matches `\section{...}` without `\subsection` or `\section*`
        let sectionWhole = try EditorFindReplaceService.findMatches(
            in: sample,
            query: #"\section"#,
            options: EditorFindOptions(caseSensitive: true, wholeWord: true, useRegex: false)
        ).get()
        #expect(sectionWhole.count == 1)
        #expect(sectionWhole[0].line == 1)

        // 3. Literal replacement treats `$` and `\` literally (safe for inline LaTeX math!)
        let literalReplace = try EditorFindReplaceService.replaceAll(
            in: "Value x = 1 and x = 2.",
            query: "x",
            replacement: #"$\alpha_1$"#,
            options: EditorFindOptions(caseSensitive: true, wholeWord: true, useRegex: false)
        ).get()
        #expect(literalReplace.count == 2)
        #expect(literalReplace.updatedSource == #"Value $\alpha_1$ = 1 and $\alpha_1$ = 2."#)

        // 4. Regex search + capture-group template replacement
        let regexReplace = try EditorFindReplaceService.replaceAll(
            in: #"\textbf{alpha} and \textbf{beta}"#,
            query: #"\\textbf\{([a-z]+)\}"#,
            replacement: #"\emph{$1}"#,
            options: EditorFindOptions(caseSensitive: true, wholeWord: false, useRegex: true)
        ).get()
        #expect(regexReplace.count == 2)
        #expect(regexReplace.updatedSource == #"\emph{alpha} and \emph{beta}"#)

        // 5. Invalid regular expression surfaces structured error instead of crashing
        let invalidRegexResult = EditorFindReplaceService.findMatches(
            in: sample,
            query: "[unclosed",
            options: EditorFindOptions(useRegex: true)
        )
        switch invalidRegexResult {
        case .success:
            Issue.record("Expected invalid regex failure")
        case .failure(let err):
            #expect(err.localizedDescription.contains("Invalid regular expression"))
        }
    }

    @Test func ukEnglishSpellCheckerOrthographyMaskingAndSuggestions() {
        #expect(SpellCheckLanguage.ukEnglish.rawValue == "en_GB")
        #expect(SpellCheckLanguage.ukEnglish.displayName == "English (UK)")

        let doc = #"""
        \documentclass{article}
        \usepackage{color}
        \definecolor{accent}{gray}{0.5}
        \begin{document}
        % Comment with color and center should be ignored
        \begin{center}
        Our UK prose uses colour, behaviour, analyse, centre, theatre, defence, catalogue, modelling, travelling, aluminium, artefact, and grey cleanly in LaTeX and SyncTeX.
        \end{center}
        However, ``Color'' and behavior---analyze in the center of the theater with gray artifacts should be flagged!
        Inline math $color_1 + center_2$ is masked.
        \end{document}
        """#

        let issues = LaTeXSpellCheckService.scan(source: doc, language: .ukEnglish)
        let flaggedWords = Set(issues.map(\.word))

        // Valid UK spellings & technical LaTeX terms must NOT be flagged
        for validUK in [
            "colour", "behaviour", "analyse", "centre", "theatre", "defence",
            "catalogue", "modelling", "travelling", "aluminium", "artefact", "grey",
            "LaTeX", "SyncTeX"
        ] {
            #expect(!flaggedWords.contains(validUK), "Valid UK word '\(validUK)' should not be flagged")
        }

        // Non-prose `\usepackage{color}`, `\begin{center}`, `\definecolor{...}{gray}`, and `$color_1$` must be masked,
        // while prose occurrences on line 9 ARE flagged with case-preserved UK English top suggestions!
        let expectedUSFixes: [String: String] = [
            "Color": "Colour",
            "behavior": "behaviour",
            "analyze": "analyse",
            "center": "centre",
            "theater": "theatre",
            "gray": "grey",
            "artifacts": "artefacts"
        ]

        for (usWord, ukSuggestion) in expectedUSFixes {
            let matching = issues.filter { $0.word == usWord }
            #expect(matching.count == 1, "Expected exactly 1 prose match for '\(usWord)', got \(matching.count)")
            if let hit = matching.first {
                #expect(hit.line == 9)
                #expect(hit.language == .ukEnglish)
                #expect(hit.suggestions.first == ukSuggestion)
            }
        }
    }

    @Test @MainActor func documentViewModelFindReplaceAndSpellCheckWorkflows() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPFindSpellTests-\(UUID().uuidString)", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPFindSpellTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        vm.autoCompileEnabled = false

        // Default out-of-the-box spellcheck state: enabled & pinned to UK English
        #expect(vm.proseSpellCheckEnabled == true)
        #expect(vm.spellCheckLanguage == .ukEnglish)

        vm.sourceText = """
        \\documentclass{article}
        \\begin{document}
        The color metric and color gradient measure domainwordx behavior.
        \\end{document}
        """
        vm.managedBibContent = """
        @article{smith2025,
          author = {Smith, Jane},
          title = {Optimization in Practice},
          year = {2025}
        }
        """

        // 1. Open UK Spell Checker bar -> detects `color` (x2), `domainwordx`, and `behavior` immediately
        vm.openSpellCheckerBar()
        #expect(vm.editorBarMode == .spellCheck)
        #expect(vm.spellingIssues.filter { $0.word == "color" }.count == 2)
        #expect(vm.spellingIssues.contains(where: { $0.word == "behavior" }))
        #expect(vm.spellingIssues.contains(where: { $0.word == "domainwordx" }))

        // Replace All spelling occurrences for `color` -> `colour`
        let replacedColors = vm.replaceAllSpellingOccurrences(word: "color", with: "colour")
        #expect(replacedColors == 2)
        #expect(vm.sourceText.contains("The colour metric and colour gradient"))
        #expect(!vm.spellingIssues.contains(where: { $0.word == "color" }))

        // Learn custom word into UK dictionary & verify persistence across ViewModel reload
        vm.learnSpellingWord("domainwordx")
        #expect(!vm.spellingIssues.contains(where: { $0.word == "domainwordx" }))
        #expect(vm.learnedSpellingWordsList == ["domainwordx"])

        let vmReloaded = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        #expect(vmReloaded.learnedSpellingWordsList == ["domainwordx"])

        vm.unlearnSpellingWord("domainwordx")
        #expect(vm.spellingIssues.contains(where: { $0.word == "domainwordx" }))

        // 2. Find & Replace workflows on `.tex` and `.bib` buffers
        vm.currentEditorSelectionText = "colour"
        vm.openFindBar(withReplace: true, seedFromSelection: true)
        #expect(vm.editorBarMode == .findAndReplace)
        #expect(vm.findQuery == "colour")
        #expect(vm.findMatches.count == 2)
        #expect(vm.activeFindMatchIndex == 0)

        vm.findNextMatch()
        #expect(vm.activeFindMatchIndex == 1)
        vm.findPreviousMatch()
        #expect(vm.activeFindMatchIndex == 0)

        vm.replaceQuery = "spectral colour"
        #expect(vm.replaceCurrentFindMatch() == true)
        #expect(vm.sourceText.contains("The spectral colour metric and colour gradient"))

        // Switch active buffer to `.bib` and run Replace All
        vm.activeEditorTarget = .bib
        vm.findQuery = "2025"
        vm.replaceQuery = "2026"
        #expect(vm.findMatches.count == 2)
        #expect(vm.replaceAllFindMatches() == 2)
        #expect(vm.managedBibContent.contains("smith2026"))
        #expect(vm.managedBibContent.contains("year = {2026}"))

        // 3. Render EditorFindSpellBarView in Find, Replace, and SpellCheck modes
        for barMode in [EditorBarMode.find, .findAndReplace, .spellCheck] {
            vm.editorBarMode = barMode
            let barView = EditorFindSpellBarView(viewModel: vm)
            let host = NSHostingView(rootView: barView)
            host.frame = NSRect(x: 0, y: 0, width: 820, height: 80)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.height > 28)
        }
    }

    @Test func spellCheckerIgnoresValidLaTeXCommandsKeywordsAndSpecifiers() {
        let complexLaTeX = #"""
        \documentclass[11pt,a4paper]{article}
        \usepackage[dvipsnames]{xcolor}
        \begin{document}
        \pagestyle{fancy}
        \pagenumbering{roman}
        \setlength{\parindent}{0pt}
        \newcommand{\custommacro}[1]{nonexistentmacrotoken #1}
        \def\rawhelper{internalrawtoken}
        \makeatletter
        \def\@internal@hook{atlettertoken}
        \makeatother

        % Inline code, paths, emails, hyperlinks, colors, SI units, chemistry & accents
        Inline identifier \texttt{\textbackslash l\_card\_border\_bool} and \path{figures/raw_plot_v2.pdf} and contact janedoe@stanford.edu.
        Link \href{https://example.com/color/gray}{valid British colour link} and \href{https://example.com/slug}{mispelledlinktext}.
        Colour macros \color{gray} and \textcolor{gray}{valid grey prose} versus \textcolor{citeblue}{recieve} and \fcolorbox{red!60}{gray!10}{clean box}.
        Units \qty{450}{ms}, \qtyrange{10}{20}{kHz}, \SI{9.81}{m.s^{-2}}, \unit{kPa}, and reaction \ce{HCl + NaOH -> NaCl + H2O}.
        Accented names Schr\"{o}dinger, G\"{o}del, Erd\H{o}s, Poincar\'{e}, na\"{i}ve, and fa\c{c}ade.
        Custom key-value options \RenderCard[title={Card}, color={teal!75!black}, border=false]{Card prose is clean.}
        Foreign quote \foreignlanguage{french}{Bonjour tout le monde}.

        \begin{minipage}[t]{0.48\textwidth}
        \begin{tabular}{@{}lcr@{}}
        \toprule
        \multicolumn{2}{|c|}{Header Title} & Value \\
        \cmidrule(lr){1-2}
        \multirow{2}{*}{Group} & Alpha & 1.0 \\
        \bottomrule
        \end{tabular}
        \end{minipage}

        \begin{tabularx}{\textwidth}{@{}lXr@{}}
        Left & Middle prose with clearrtypo & Right \\
        \end{tabularx}
        \end{document}
        Trailing scratch notes after end document with color and badwordafterend should be ignored.
        """#

        let masked = LaTeXSpellCheckService.maskedProseString(from: complexLaTeX)
        #expect((masked as NSString).length == (complexLaTeX as NSString).length)

        let issues = LaTeXSpellCheckService.scan(source: complexLaTeX, language: .ukEnglish)
        let flaggedWords = Set(issues.map(\.word))

        // 1. None of the LaTeX command names, arguments, column specs, color names, units, chemistry, accents, or code tokens may be flagged
        let mustIgnoreLaTeXTokens = [
            "fancy", "roman", "parindent", "nonexistentmacrotoken", "internalrawtoken", "atlettertoken",
            "textbackslash", "bool", "janedoe", "stanford",
            "gray", "citeblue", "ms", "kHz", "kPa", "HCl", "NaOH", "NaCl",
            "Schr", "dinger", "Erd", "Poincar", "fa", "ade",
            "teal", "Bonjour", "tout", "monde",
            "textwidth", "lcr", "lr", "lXr",
            "badwordafterend"
        ]
        for token in mustIgnoreLaTeXTokens {
            #expect(!flaggedWords.contains(token), "Valid LaTeX token/argument '\(token)' should be ignored by spellchecker")
        }

        // 2. Real prose typos inside link text, \textcolor{...}{prose}, and table cells MUST still be caught with accurate ranges!
        #expect(flaggedWords.contains("mispelledlinktext"))
        #expect(flaggedWords.contains("recieve"))
        #expect(flaggedWords.contains("clearrtypo"))
        for issue in issues {
            let sliced = (complexLaTeX as NSString).substring(with: issue.nsRange)
            #expect(sliced == issue.word)
        }

        // 3. Built-in default LaTeX3 showcase template must produce 0 false-positive spelling errors
        let defaultIssues = LaTeXSpellCheckService.scan(
            source: LaTeXCatalog.defaultTemplate.content,
            language: .ukEnglish
        )
        #expect(defaultIssues.isEmpty, "Expected 0 spelling issues in default LaTeX3 template, got: \(defaultIssues.map(\.word))")
    }

    @Test func spellCheckerChecksFreeTextInsideTitleAndLaTeXControls() {
        let doc = #"""
        \documentclass[11pt,a4paper]{article}
        \usepackage[dvipsnames]{xcolor}
        \newtheorem{thm}{Main Theorm}[section]
        %\title{CommentedOutTypppoShouldBeIgnored}
        \title[Short Disertation]{\textbf{Modern \LaTeX3 Color Architecture}\\[4pt] Powered by \texttt{expl3_ident} and Algorthms}
        \subtitle{Empircal Evaluation}
        \thanks{Supported by Resarch Grant 42.}
        \keywords{typesetting, optimzation}
        \lhead{Runing Header}
        \begin{abstract}
        Preamble abstrct free text before begin document.
        \end{abstract}
        \begin{document}
        \maketitle
        \section[Toc Secton]{Introductory Secton}
        \begin{thm}[Convergnce Bound]
        Theorem body with \emph{emphsis} and \footnote{Footnotee typo}.
        \end{thm}
        \begin{figure}[htbp]
          \caption[Short Captin]{Detailed Figure Captin}
        \end{figure}
        \captionof{table}{Standalone Tabl Caption}
        \RenderCard[title={Fourir Card}, color={teal!75!black}]{Body text.}
        \end{document}
        """#

        let issues = LaTeXSpellCheckService.scan(source: doc, language: .ukEnglish)
        let flaggedWords = Set(issues.map(\.word))

        // Every free-text typo / US spelling inside preamble & body LaTeX controls MUST be caught
        let expectedCaught = [
            "Theorm",
            "Disertation", "Color", "Algorthms",
            "Empircal",
            "Resarch",
            "optimzation",
            "Runing",
            "abstrct",
            "Secton",
            "Convergnce", "emphsis", "Footnotee",
            "Captin",
            "Tabl",
            "Fourir"
        ]
        for word in expectedCaught {
            #expect(flaggedWords.contains(word), "Expected free-text typo '\(word)' inside LaTeX control to be flagged")
        }

        // Meanwhile LaTeX commands, package/option keywords, commented titles, and \texttt code inside \title remain ignored
        let expectedIgnored = [
            "CommentedOutTypppoShouldBeIgnored",
            "dvipsnames", "xcolor", "thm", "expl3_ident",
            "maketitle", "htbp", "table", "teal"
        ]
        for token in expectedIgnored {
            #expect(!flaggedWords.contains(token), "Expected LaTeX token '\(token)' to remain ignored")
        }

        // Verify exact NSRange alignment for free text inside \title{...}
        for issue in issues {
            let slice = (doc as NSString).substring(with: issue.nsRange)
            #expect(slice == issue.word)
        }
    }

    @Test @MainActor func followCursorAutoSyncJumpsPDFAndSuppressesBackwardSyncBounce() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPFollowCursorTests-\(UUID().uuidString)", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPFollowCursorTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        vm.autoCompileEnabled = false

        let box1 = SyncTeXBox(page: 1, inputID: 1, line: 10, xPt: 72, yTopPt: 140, widthPt: 220, heightPt: 12, depthPt: 3)
        let box2 = SyncTeXBox(page: 2, inputID: 1, line: 45, xPt: 72, yTopPt: 360, widthPt: 240, heightPt: 12, depthPt: 3)
        vm.synctexData = SyncTeXData(inputs: [1: "main.tex"], boxes: [box1, box2])

        // Default is opt-in (false); moving cursor does not trigger forwardSyncBox when disabled
        #expect(vm.autoSyncPDFToCursorEnabled == false)
        vm.cursorLine = 10
        try? await Task.sleep(nanoseconds: 180_000_000)
        #expect(vm.forwardSyncBox == nil)

        // Enabling Follow Cursor immediately syncs PDF to current cursorLine and persists in UserDefaults
        vm.autoSyncPDFToCursorEnabled = true
        #expect(vm.forwardSyncBox == box1)

        let vmReloaded = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        #expect(vmReloaded.autoSyncPDFToCursorEnabled == true)

        // Moving cursor to line 45 automatically jumps forwardSyncBox to page 2 box2 after debounce
        vm.forwardSyncBox = nil
        vm.cursorLine = 45
        try? await Task.sleep(nanoseconds: 180_000_000)
        #expect(vm.forwardSyncBox == box2)

        // Editing `.bib` buffer does not misfire SyncTeX forward jumps
        vm.forwardSyncBox = nil
        vm.activeEditorTarget = .bib
        vm.cursorLine = 10
        try? await Task.sleep(nanoseconds: 180_000_000)
        #expect(vm.forwardSyncBox == nil)

        // Backward SyncTeX (PDF -> Editor click) updates jumpToLineRequest without bouncing forwardSyncBox back
        vm.activeEditorTarget = .tex
        vm.forwardSyncBox = nil
        vm.handleBackwardSync(page: 1, xPt: 80, yTopPt: 138)
        #expect(vm.jumpToLineRequest == 10)
        vm.cursorLine = 45
        vm.handleBackwardSync(page: 1, xPt: 80, yTopPt: 138)
        vm.cursorLine = 10 // Simulates editor responding to jumpToLineRequest = 10
        try? await Task.sleep(nanoseconds: 180_000_000)
        #expect(vm.forwardSyncBox == nil)
    }

    // MARK: - Native ARM64 Local Commit LLM & LaTeX Diff Summarizer Tests

    @Test func latexCommitDiffSummarizerDetectsSectionsBibEntriesFiguresAndTruncatesLargeDiffs() {
        let source = """
        \\documentclass{article}
        \\begin{document}
        \\section{Introduction}
        Initial background paragraph.

        \\section{Methodology}
        We formulate our convergence theorem:
        \\begin{equation}
        E = mc^2
        \\end{equation}
        \\includegraphics[width=0.8\\textwidth]{figures/architecture.pdf}
        As shown in \\parencite{knuth1984}.
        \\end{document}
        """

        let longParagraph = String(repeating: " Detailed empirical derivation of matrix bounds.", count: 180)
        let unifiedDiff = """
        diff --git a/.latexap-workspace.json b/.latexap-workspace.json
        +++ b/.latexap-workspace.json
        @@ -1,2 +1,2 @@
        +"updatedAt": "2026-12-20T11:00:00Z"
        diff --git a/projects/paper/main.pdf b/projects/paper/main.pdf
        Binary files a/projects/paper/main.pdf and b/projects/paper/main.pdf differ
        diff --git a/projects/paper/main.tex b/projects/paper/main.tex
        --- a/projects/paper/main.tex
        +++ b/projects/paper/main.tex
        @@ -7,2 +7,8 @@
         We formulate our convergence theorem:
        +\\begin{equation}
        +E = mc^2
        +\\end{equation}
        +\\includegraphics[width=0.8\\textwidth]{figures/architecture.pdf}
        +As shown in \\parencite{knuth1984}.
        +\(longParagraph)
        diff --git a/projects/paper/references.bib b/projects/paper/references.bib
        --- a/projects/paper/references.bib
        +++ b/projects/paper/references.bib
        @@ -1,0 +1,5 @@
        +@article{knuth1984,
        +  author = {Donald E. Knuth},
        +  title = {Literate Programming},
        +  year = {1984}
        +}
        """

        let raw = ProjectGitDiffRaw(
            projectDisplayName: "Thesis Paper",
            projectRelativePath: "projects/paper",
            changedFiles: [
                GitFileChange(relativePath: "projects/paper/main.tex", status: "M"),
                GitFileChange(relativePath: "projects/paper/references.bib", status: "M"),
                GitFileChange(relativePath: "projects/paper/main.pdf", status: "M")
            ],
            unifiedDiff: unifiedDiff
        )

        let summary = LaTeXCommitDiffSummarizer.summarize(rawDiff: raw, currentSourceText: source)
        #expect(summary.touchedSections == ["Methodology"])
        #expect(summary.addedBibKeys == ["knuth1984"])
        #expect(summary.citedKeysAdded == ["knuth1984"])
        #expect(summary.addedFigures.contains("architecture.pdf"))
        #expect(summary.modifiedMathBlocksCount > 0)
        #expect(summary.semanticBadges.contains("§ Methodology"))
        #expect(summary.semanticBadges.contains("+1 BibTeX"))
        #expect(summary.semanticBadges.contains("+1 Figure"))
        #expect(summary.semanticBadges.contains("Math"))
        #expect(!summary.promptContext.contains(".latexap-workspace.json"))
        #expect(summary.promptContext.count <= LaTeXCommitDiffSummarizer.maxPromptDiffCharacters + 900)
        #expect(summary.heuristicSuggestion.subject.contains("Methodology"))
    }

    @Test func localCommitLLMSanitizerCleansThinkBlocksMarkdownQuotesAndLongSubjects() {
        let rawQwen3 = """
        <think>
        The user modified the Methodology section and added knuth1984 to references.bib.
        </think>
        ```text
        Suggested commit message: "Revisions: Expand Methodology equation proof and cite knuth1984."
        ```<|im_end|>
        """
        let cleaned = LocalCommitLLMService.sanitizeCommitSuggestion(
            rawOutput: rawQwen3,
            engineBadge: "Qwen3-0.6B • Metal",
            fallbackSubject: "Revisions: Update paper"
        )
        #expect(cleaned.isLLMGenerated == true)
        #expect(cleaned.subject == "Revisions: Expand Methodology equation proof and cite knuth1984")
        #expect(cleaned.details == nil)

        // Overlong subject (>72 chars) is truncated cleanly at a word boundary
        let overlong = "Revisions: Comprehensively rewrite the Theoretical Framework section with asymptotic convergence guarantees and new proofs"
        let truncated = LocalCommitLLMService.sanitizeCommitSuggestion(
            rawOutput: overlong,
            engineBadge: "Qwen2.5-1.5B • Metal",
            fallbackSubject: "Fallback"
        )
        #expect(truncated.subject.count <= 72)
        #expect(truncated.subject.hasSuffix("…"))

        // Empty / unclosed think output falls back safely to deterministic LaTeX diff subject
        let broken = "<think>Still thinking without closing..."
        let fallback = LocalCommitLLMService.sanitizeCommitSuggestion(
            rawOutput: broken,
            engineBadge: "Qwen3-0.6B • Metal",
            fallbackSubject: "Citations: Add knuth1984 to bibliography"
        )
        #expect(fallback.isLLMGenerated == false)
        #expect(fallback.subject == "Citations: Add knuth1984 to bibliography")
    }

    @Test func localCommitLLMServiceRejectsNonLoopbackOllamaAndVerifiesSHA256Checksums() async throws {
        #expect(LocalCommitLLMService.isValidLoopbackOllamaBaseURL(URL(string: "http://127.0.0.1:11434")!) == true)
        #expect(LocalCommitLLMService.isValidLoopbackOllamaBaseURL(URL(string: "http://localhost:11434")!) == true)
        #expect(LocalCommitLLMService.isValidLoopbackOllamaBaseURL(URL(string: "https://api.openai.com/v1")!) == false)
        #expect(LocalCommitLLMService.isValidLoopbackOllamaBaseURL(URL(string: "http://192.168.1.42:11434")!) == false)
        #expect(LocalCommitLLMService.isValidLoopbackOllamaBaseURL(URL(string: "file:///tmp/socket")!) == false)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPLLMSecurity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sampleFile = tempDir.appendingPathComponent("weights.bin")
        try Data("latexap-apple-silicon-metal".utf8).write(to: sampleFile)
        let digest = try LocalCommitLLMService.computeSHA256Hex(of: sampleFile)
        #expect(digest.count == 64)
        #expect(try LocalCommitLLMService.verifySHA256(of: sampleFile, expectedHex: digest) == true)
        #expect(try LocalCommitLLMService.verifySHA256(
            of: sampleFile,
            expectedHex: String(repeating: "0", count: 64)
        ) == false)

        // Non-loopback Ollama URL returns zero models without making external network calls
        let remoteBlockedService = LocalCommitLLMService(
            storageDirectory: tempDir.appendingPathComponent("Store"),
            ollamaBaseURL: URL(string: "https://evil.example.com:11434")!
        )
        let detected = await remoteBlockedService.detectLocalOllamaModels()
        #expect(detected.isEmpty)
    }

    @Test @MainActor func commitSuggestionDialogPopulatesFromMockLLMAndPreservesManualUserEdits() async throws {
        actor ControlledMockCommitLLM: CommitMessageGenerating {
            nonisolated let isAppleSiliconNative: Bool = true
            var callCount = 0
            var delayNanoseconds: UInt64 = 80_000_000

            func setDelay(_ ns: UInt64) {
                delayNanoseconds = ns
            }

            func storageDirectoryURL() async -> URL {
                FileManager.default.temporaryDirectory
            }

            func installedPresets() async -> Set<LocalGGUFModelPreset> {
                [.qwen25_1_5b_q4km]
            }

            func currentInstallState(for preset: LocalGGUFModelPreset) async -> LocalLLMInstallState {
                .ready(preset: preset)
            }

            func detectLocalOllamaModels() async -> [String] {
                []
            }

            func installModelPreset(
                _ preset: LocalGGUFModelPreset,
                onProgress: @Sendable @escaping (LocalLLMInstallState) -> Void
            ) async throws {
                onProgress(.ready(preset: preset))
            }

            func deleteModelPreset(_ preset: LocalGGUFModelPreset) async throws {}

            func generateCommitSuggestion(
                for summary: LaTeXCommitDiffSummary,
                preference: LocalLLMBackendPreference,
                ggufPreset: LocalGGUFModelPreset,
                preferredOllamaModel: String?
            ) async -> CommitMessageSuggestion {
                callCount += 1
                let idx = callCount
                try? await Task.sleep(nanoseconds: delayNanoseconds)
                return CommitMessageSuggestion(
                    subject: "Revisions: Prove Methodology bound (#\(idx))",
                    details: nil,
                    engineBadge: "Qwen2.5-1.5B • Metal",
                    isLLMGenerated: true
                )
            }
        }

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPCommitDialogTests-\(UUID().uuidString)", isDirectory: true)
        let bareRemoteURL = tempRoot.appendingPathComponent("remote.git", isDirectory: true)
        let reposStorageURL = tempRoot.appendingPathComponent("ReposStorage", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: bareRemoteURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: reposStorageURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)

        let suiteName = "LaTeXaPCommitDialogTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let initProc = Process()
        initProc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        initProc.arguments = ["init", "--bare", "--initial-branch=main", bareRemoteURL.path]
        try initProc.run()
        initProc.waitUntilExit()

        let mockLLM = ControlledMockCommitLLM()
        let credStore = InMemoryGitCredentialStore()
        let gitService = GitRepositoryService(
            repositoriesRootDirectory: reposStorageURL,
            credentialStore: credStore,
            allowLocalTestBareRemotes: true
        )
        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false,
            gitRepositoryService: gitService,
            gitCredentialStore: credStore,
            commitLLMService: mockLLM
        )
        vm.autoCompileEnabled = false

        await vm.connectGitHubRepository(
            remoteURL: bareRemoteURL.path,
            branch: "main",
            authMethod: .sshKey,
            autoPushOnSave: false,
            includePDFsInCommits: false
        )
        #expect(vm.activeRepo != nil)

        await vm.createProjectInActiveRepo(displayName: "ARM LLM Paper")
        #expect(vm.activeProject != nil)

        // Make edits to Methodology section and references.bib
        vm.sourceText = """
        \\documentclass{article}
        \\begin{document}
        \\section{Methodology}
        Added new convergence bound derivation.
        \\end{document}
        """
        vm.managedBibContent = "@article{knuth1984, author={Knuth, D.}, title={Literate Programming}, year={1984}}"

        // Open Commit Suggestion Dialog -> immediately seeds heuristic draft, then upgrades to Metal LLM suggestion
        await vm.presentCommitSuggestionDialog(asModalSheet: true, skipIfNoChanges: true)
        #expect(vm.showCommitSuggestionSheet == true)
        #expect(vm.commitDiffSemanticBadges.contains("§ Methodology"))

        try? await Task.sleep(nanoseconds: 160_000_000)
        #expect(vm.commitMessageDraft == "Revisions: Prove Methodology bound (#1)")
        #expect(vm.commitSuggestionIsFromLLM == true)
        #expect(vm.commitSuggestionEngineBadge == "Qwen2.5-1.5B • Metal")

        // If user starts typing manually while regeneration is in flight, async LLM completion must NOT clobber user's text
        await mockLLM.setDelay(140_000_000)
        vm.sourceText += "\n% minor tweak\n"
        await vm.presentCommitSuggestionDialog(asModalSheet: true, skipIfNoChanges: false)
        vm.commitMessageDraft = "Draft: My handwritten milestone note"
        #expect(vm.hasUserEditedCommitDraftManually == true)
        try? await Task.sleep(nanoseconds: 220_000_000)
        #expect(vm.commitMessageDraft == "Draft: My handwritten milestone note")

        // Explicit click on Regenerate intentionally replaces draft with a fresh LLM suggestion
        await mockLLM.setDelay(40_000_000)
        vm.regenerateCommitMessageSuggestion()
        try? await Task.sleep(nanoseconds: 120_000_000)
        #expect(vm.commitMessageDraft == "Revisions: Prove Methodology bound (#3)")

        // Committing records the descriptive LLM-generated commit message in Git history
        await vm.saveAndCommitCurrentProject(customMessage: vm.commitMessageDraft, pushImmediately: false)
        vm.dismissCommitSuggestionDialog()
        #expect(vm.showCommitSuggestionSheet == false)
        #expect(vm.projectCommitHistory.first?.message == "Revisions: Prove Methodology bound (#3)")
    }

    // MARK: - Large-Document Editor Keystroke Responsiveness & Incremental Highlighting Tests

    @Test @MainActor func largeDocumentEditorTypingLatencyAndParagraphHighlightBenchmark() async throws {
        // Build a ~55 KB (~8,500-word) LaTeX physics manuscript with 1,300-char paragraphs,
        // inline math, equations, citations, and 45+ prose spelling typos.
        let sectionBlock = """
        \\section{Diffraction Analysis}
        In single slit diffraciton the slit of width $a$ is placed at distance $z$ from the screen, producing $\\lambda_{green} = (504 \\pm 126) \\text{nm}$ and $\\lambda_{red} = (662 \\pm 23) \\text{nm}$ \\cite{young2020doubleslit}. Using a whitboard with magenets and a micrscope verier scale, we measured maixma seperation across multiple grattings to calcuale reduced $\\chi^2 = 4.50$ values and uncerainties \\ref{eq:diffrac}.
        \\begin{equation}
          y_n \\cos(\\theta_n) = \\frac{\\lambda z}{d} n \\label{eq:diffrac}
        \\end{equation}

        """
        let largeDoc = """
        \\documentclass[12pt,a4paper]{article}
        \\usepackage{amsmath,amssymb,graphicx}
        \\title{\\textbf{Determining laser wavelengths using slits and diffraction gratings}}
        \\begin{document}
        \(String(repeating: sectionBlock, count: 100))
        \\section{Discussion}
        Active typing paragraph: 
        \\end{document}
        """

        #expect(largeDoc.utf16.count > 50_000)

        // 1. Verify paragraph-scoped incremental syntax highlighting matches full-document highlighting
        //    and runs in < 2 ms per keystroke on a >50 KB NSTextStorage.
        let incrementalStorage = NSTextStorage(string: largeDoc)
        LaTeXSyntaxHighlighter.shared.highlight(
            textStorage: incrementalStorage,
            fontSize: 13.5,
            theme: .studioLight,
            lightBackground: true
        )

        let insertionAnchor = (largeDoc as NSString).range(of: "Active typing paragraph: ").location + 25
        let typedFragment = "We observed color shifts and\\alpha "
        var cursorOffset = insertionAnchor
        var lineOffsets = LineNumberGutterView.computeLineStartOffsets(for: incrementalStorage.mutableString)

        let highlightStart = ContinuousClock.now
        for ch in typedFragment {
            let s = String(ch)
            let len = s.utf16.count
            incrementalStorage.replaceCharacters(in: NSRange(location: cursorOffset, length: 0), with: s)
            LineNumberGutterView.applyIncrementalEdit(
                to: &lineOffsets,
                editLocation: cursorOffset,
                replacedLength: 0,
                insertedLength: len,
                mightAffectNewlines: ch == "\n",
                nsString: incrementalStorage.mutableString
            )
            LaTeXSyntaxHighlighter.shared.highlight(
                textStorage: incrementalStorage,
                fontSize: 13.5,
                theme: .studioLight,
                lightBackground: true,
                targetRange: NSRange(location: cursorOffset, length: len)
            )
            _ = LaTeXAutoCompleteEngine.extractQuery(
                inNSString: incrementalStorage.mutableString,
                cursorLocation: cursorOffset + len
            )
            cursorOffset += len
        }
        let highlightElapsed = ContinuousClock.now - highlightStart
        let highlightTotalMs = Double(highlightElapsed.components.seconds) * 1000.0 +
            Double(highlightElapsed.components.attoseconds) / 1e15

        // 35 consecutive keystrokes (highlight + line-offset index + autocomplete query) must finish well under 60 ms total (< 1.7 ms/keystroke)
        #expect(highlightTotalMs < 60.0)

        let referenceStorage = NSTextStorage(string: incrementalStorage.string)
        LaTeXSyntaxHighlighter.shared.highlight(
            textStorage: referenceStorage,
            fontSize: 13.5,
            theme: .studioLight,
            lightBackground: true
        )
        let alphaLoc = (incrementalStorage.string as NSString).range(of: "\\alpha").location
        #expect(alphaLoc != NSNotFound)
        let incColor = incrementalStorage.attribute(.foregroundColor, at: alphaLoc, effectiveRange: nil) as? NSColor
        let refColor = referenceStorage.attribute(.foregroundColor, at: alphaLoc, effectiveRange: nil) as? NSColor
        #expect(incColor == refColor)

        // 2. Verify DocumentViewModel main-thread keystroke cost stays instantaneous (< 40 ms total for 30 keystrokes)
        //    even with UK English prose spellchecking enabled on a document with dozens of typos.
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPPerfTests-\(UUID().uuidString)", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPPerfTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        vm.autoCompileEnabled = false
        vm.proseSpellCheckEnabled = true
        vm.sourceText = largeDoc

        // Warm initial background spellcheck once
        vm.refreshSpellingIssues()
        #expect(!vm.spellingIssues.isEmpty)

        // Simulate 30 rapid keystrokes on @MainActor
        var working = largeDoc
        let vmKeystrokeStart = ContinuousClock.now
        for idx in 0..<30 {
            working.insert(contentsOf: "x", at: working.index(working.endIndex, offsetBy: -16))
            vm.sourceText = working
            vm.currentEditorSelectionLocation = insertionAnchor + idx
        }
        let vmKeystrokeElapsed = ContinuousClock.now - vmKeystrokeStart
        let vmTotalMs = Double(vmKeystrokeElapsed.components.seconds) * 1000.0 +
            Double(vmKeystrokeElapsed.components.attoseconds) / 1e15

        // 30 consecutive main-thread keystrokes in DocumentViewModel must complete in < 45 ms total (< 1.5 ms/keystroke)
        #expect(vmTotalMs < 45.0)
    }

    @Test func indexedSyncTeXParserMatchesLinearReferenceAndRunsSubMillisecondOn50kBoxes() {
        var lines: [String] = [
            "SyncTeX Version:1",
            "Input:1:/tmp/thesis.tex",
            "Magnification:1000",
            "Unit:1"
        ]
        lines.reserveCapacity(50_200)

        let totalPages = 50
        let boxesPerPage = 1_000
        var lineCounter = 2
        for page in 1...totalPages {
            lines.append("{\(page)")
            for row in 0..<boxesPerPage {
                let srcLine = lineCounter + (row / 2) * 3
                let xSp = 4_736_286 + (row % 4) * 2_000_000
                let ySp = 5_000_000 + row * 40_000
                let wSp = (row % 2 == 0) ? 14_000_000 : 8_000_000
                lines.append("h1,\(srcLine):\(xSp),\(ySp):\(wSp),786432,196608")
            }
            lines.append("}\(page)")
            lineCounter += 1_600
        }

        let rawData = Data(lines.joined(separator: "\n").utf8)
        let parsed = SyncTeXParser.parse(decompressedData: rawData)
        #expect(parsed.inputs[1] == "/tmp/thesis.tex")
        #expect(parsed.boxes.count == 50_000)

        // Exact line lookup
        let exact = parsed.forwardSearch(line: 5)
        #expect(exact?.line == 5)
        #expect(exact?.page == 1)

        // Nearest-line fallback when cursor sits on blank line 6 (between 5 and 8 -> closest is 5, distance 1 vs 2)
        let nearest = parsed.forwardSearch(line: 6)
        #expect(nearest?.line == 5)
        let nearestUp = parsed.forwardSearch(line: 7)
        #expect(nearestUp?.line == 8)

        // Page-partitioned backward lookup on page 25
        if let page25Box = parsed.boxes.first(where: { $0.page == 25 }) {
            let backLine = parsed.backwardSearch(page: 25, xPt: page25Box.xPt + 4, yTopPt: page25Box.yTopPt - 2)
            #expect(backLine == page25Box.line)
        }

        // Benchmark: 1,000 forward lookups across 50,000 boxes must finish in < 20 ms total (< 0.02 ms/lookup)
        let lookupStart = ContinuousClock.now
        for i in 1...1_000 {
            _ = parsed.forwardSearch(line: i * 40)
        }
        let lookupElapsed = ContinuousClock.now - lookupStart
        let lookupMs = Double(lookupElapsed.components.seconds) * 1000.0 +
            Double(lookupElapsed.components.attoseconds) / 1e15
        #expect(lookupMs < 20.0)
    }

    @Test @MainActor func coalescedEditorFlushGuaranteesImmediateSyncBeforeActions() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaTeXaPFlushTests-\(UUID().uuidString)", isDirectory: true)
        let fontsDir = tempRoot.appendingPathComponent("Fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let suiteName = "LaTeXaPFlushTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let vm = DocumentViewModel(
            initialTemplate: LaTeXCatalog.blankTemplate,
            fontLibraryService: FontLibraryService(storageDirectory: fontsDir),
            userDefaults: defaults,
            compileOnInit: false
        )
        vm.autoCompileEnabled = false

        var pendingBuffer = "\\documentclass{article}\n\\begin{document}\nCoalesced needle text\n\\end{document}\n"
        var hasPending = true
        vm.registerEditorTextFlushHandler { [weak vm] in
            guard hasPending, let vm else { return }
            hasPending = false
            vm.sourceText = pendingBuffer
        }

        // Find Bar synchronously flushes pending keystrokes before searching
        vm.findQuery = "needle"
        vm.openFindBar(withReplace: false, seedFromSelection: false)
        #expect(vm.sourceText.contains("Coalesced needle text"))
        #expect(vm.findMatches.count == 1)

        // Switching editor buffer target (.tex -> .bib) flushes pending edits before target switches
        pendingBuffer = "\\documentclass{article}\n\\begin{document}\nFlushed before bib switch\n\\end{document}\n"
        hasPending = true
        vm.activeEditorTarget = .bib
        #expect(vm.sourceText.contains("Flushed before bib switch"))
    }

    @Test func backgroundStaticAnalyzersBenchmarkOnLargeManuscript() {
        let chunk = """
        \\section{Experimental Results}
        We measured diffraction maxima \\cite{young2020} across Equation~\\ref{eq:main} with $\\lambda = 532$ nm.
        \\begin{equation}
        y_n = \\frac{n \\lambda z}{d} \\label{eq:main}
        \\end{equation}

        """
        let doc = """
        \\documentclass{article}
        \\usepackage{amsmath,graphicx}
        \\begin{document}
        \\begin{abstract}
        Concise summary of experimental laser diffraction measurements.
        \\end{abstract}
        \(String(repeating: chunk, count: 160))
        \\end{document}
        """
        let bib = "@article{young2020, author={Young, T.}, title={Interference}, year={2020}}"

        let start = ContinuousClock.now
        let outline = OutlineParser.parse(source: doc)
        let lint = Expl3Linter.lint(source: doc)
        let bibs = BibliographyService.extractEntries(fromSource: doc, bibFileContent: bib)
        let labels = BibliographyService.extractLabels(from: doc)
        let docStats = Expl3Linter.computeStatistics(source: doc)
        let acadStats = Expl3Linter.computeAcademicStatistics(source: doc, bibEntries: bibs, pageCount: 12)
        let preflight = AcademicPreflightService.analyze(
            source: doc,
            bibEntries: bibs,
            diagnostics: lint,
            stats: acadStats,
            precomputedLabels: labels
        )
        let elapsed = ContinuousClock.now - start
        let totalMs = Double(elapsed.components.seconds) * 1000.0 +
            Double(elapsed.components.attoseconds) / 1e15

        #expect(outline.count == 160)
        #expect(lint.isEmpty)
        #expect(bibs.count == 1)
        #expect(labels.count == 1)
        #expect(docStats.wordCount > 1_500)
        #expect(acadStats.abstractWordCount == 7)
        #expect(preflight.unresolvedCitations.isEmpty)
        #expect(preflight.unresolvedReferences.isEmpty)
        #expect(totalMs < 150.0)
    }

    @Test @MainActor func multiFileProjectTabsOutlineAndFileAwareSyncTeX() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("LaTeXaPMultiFileTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let suiteName = "com.latexap.tests.multifile.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let mainURL = tempDir.appendingPathComponent("main.tex")
        let initialMain = """
        \\documentclass{article}
        \\begin{document}
        \\section{Overview}
        Root overview text.
        \\end{document}
        """
        try initialMain.write(to: mainURL, atomically: true, encoding: .utf8)

        let vm = DocumentViewModel(userDefaults: defaults, compileOnInit: false)
        #expect(vm.loadDocumentFromDisk(at: mainURL))
        #expect(vm.recentDocumentPaths.first == mainURL.standardizedFileURL.path)

        // Reject unsafe traversal subfile paths
        #expect(TectonicService.validatedRelativeTextFilePath("../escape.tex") == nil)
        #expect(TectonicService.validatedRelativeTextFilePath("/etc/passwd") == nil)
        #expect(vm.createNewProjectSubfile(relativePath: "../escape.tex") == false)

        // Create nested .tex subfile & .sty package file with automatic main.tex wiring
        #expect(vm.createNewProjectSubfile(
            relativePath: "sections/methods.tex",
            initialContent: "\\section{Methodology}\n\\label{sec:methods}\nSubfile prose on line 3.\n",
            insertReferenceIntoMain: true
        ))
        #expect(vm.sourceText.contains("\\input{sections/methods}"))
        #expect(vm.activeEditorTarget == .projectFile(relativePath: "sections/methods.tex"))
        #expect(vm.openBufferTabs.contains(.projectFile(relativePath: "sections/methods.tex")))

        #expect(vm.createNewProjectSubfile(
            relativePath: "macros.sty",
            insertReferenceIntoMain: true
        ))
        #expect(vm.sourceText.contains("\\usepackage{macros}"))

        // Project-wide outline and label aggregation across \input{sections/methods}
        let methodsOutline = vm.outlineItems.first { $0.title == "Methodology" }
        #expect(methodsOutline != nil)
        #expect(methodsOutline?.relativeFile == "sections/methods.tex")
        #expect(vm.documentLabels.contains { $0.label == "sec:methods" })

        if let methodsOutline {
            vm.activeEditorTarget = .tex
            vm.jumpToOutlineItem(methodsOutline)
            #expect(vm.activeEditorTarget == .projectFile(relativePath: "sections/methods.tex"))
            #expect(vm.jumpToLineRequest == methodsOutline.line)
        }

        // File-aware forward & backward SyncTeX routing between main.tex (inputID 1) and sections/methods.tex (inputID 2)
        vm.synctexData = SyncTeXData(
            inputs: [
                1: "/tmp/build/document.tex",
                2: "/tmp/build/./sections/methods.tex"
            ],
            boxes: [
                SyncTeXBox(page: 1, inputID: 1, line: 3, xPt: 72, yTopPt: 110, widthPt: 210, heightPt: 12, depthPt: 3),
                SyncTeXBox(page: 2, inputID: 2, line: 3, xPt: 72, yTopPt: 240, widthPt: 220, heightPt: 12, depthPt: 3)
            ]
        )

        // Forward sync while editing sections/methods.tex line 3 -> jumps to page 2 (not main.tex line 3 on page 1!)
        vm.activeEditorTarget = .projectFile(relativePath: "sections/methods.tex")
        vm.cursorLine = 3
        vm.triggerForwardSync()
        #expect(vm.forwardSyncBox?.page == 2)
        #expect(vm.forwardSyncBox?.inputID == 2)

        // Forward sync while editing main.tex line 3 -> jumps to page 1
        vm.activeEditorTarget = .tex
        vm.cursorLine = 3
        vm.triggerForwardSync()
        #expect(vm.forwardSyncBox?.page == 1)
        #expect(vm.forwardSyncBox?.inputID == 1)

        // Backward sync clicking page 2 box -> automatically switches editor tab to sections/methods.tex!
        vm.handleBackwardSync(page: 2, xPt: 95, yTopPt: 240)
        #expect(vm.activeEditorTarget == .projectFile(relativePath: "sections/methods.tex"))
        #expect(vm.jumpToLineRequest == 3)
    }

    @Test func editorTextTransformsFormattingWrappersAndBraceMatching() {
        let sample = "First line\n  Second line\nThird line"
        // 1. Toggle comment on lines 1-2 and toggle back off
        let sel12 = NSRange(location: 0, length: 20)
        let commented = LaTeXEditorTextTransforms.apply(command: .toggleComment, in: sample, selectedRange: sel12)
        #expect(commented?.updatedText == "% First line\n  % Second line\nThird line")
        if let commented {
            let uncommented = LaTeXEditorTextTransforms.apply(
                command: .toggleComment,
                in: commented.updatedText,
                selectedRange: commented.newSelectedRange
            )
            #expect(uncommented?.updatedText == sample)
        }

        // 2. Indent & Outdent round-trip
        if let indented = LaTeXEditorTextTransforms.apply(command: .indentSelection, in: sample, selectedRange: sel12) {
            #expect(indented.updatedText == "  First line\n    Second line\nThird line")
            let outdented = LaTeXEditorTextTransforms.apply(
                command: .outdentSelection,
                in: indented.updatedText,
                selectedRange: indented.newSelectedRange
            )
            #expect(outdented?.updatedText == sample)
        }

        // 3. Bold / Italic / Math wrap & unwrap toggle
        let wordDoc = "Important theorem"
        let wordRange = NSRange(location: 0, length: 9) // "Important"
        let bolded = LaTeXEditorTextTransforms.apply(command: .wrapBold, in: wordDoc, selectedRange: wordRange)!
        #expect(bolded.updatedText == "\\textbf{Important} theorem")
        // Pressing wrapBold again while inner text remains selected unwraps cleanly!
        let unbolded = LaTeXEditorTextTransforms.apply(command: .wrapBold, in: bolded.updatedText, selectedRange: bolded.newSelectedRange)!
        #expect(unbolded.updatedText == wordDoc)

        let mathWrapped = LaTeXEditorTextTransforms.apply(command: .wrapInlineMath, in: "x + y", selectedRange: NSRange(location: 0, length: 5))!
        #expect(mathWrapped.updatedText == "$x + y$")

        let envWrapped = LaTeXEditorTextTransforms.apply(command: .wrapEnvironment("align"), in: "a &= b", selectedRange: NSRange(location: 0, length: 6))!
        #expect(envWrapped.updatedText == "\\begin{align}\n  a &= b\n\\end{align}")

        // 4. Matching brace finder skips escaped \{ and % comments
        let braceSource = "\\section{ Outer \\{ literal % { comment }\n  {Inner} }" as NSString
        let lastCloseIdx = braceSource.length - 1
        let outerOpenIdx = braceSource.range(of: "{").location
        let matchedFromOpen = LaTeXEditorTextTransforms.findMatchingBracketPair(in: braceSource, cursorLocation: outerOpenIdx)
        #expect(matchedFromOpen?.0 == outerOpenIdx)
        #expect(matchedFromOpen?.1 == lastCloseIdx)

        let matchedFromClose = LaTeXEditorTextTransforms.findMatchingBracketPair(in: braceSource, cursorLocation: lastCloseIdx + 1)
        #expect(matchedFromClose?.0 == outerOpenIdx)
        #expect(matchedFromClose?.1 == lastCloseIdx)
    }

    @Test @MainActor func multiLanguageSpellCheckAndMagicTeXDirectives() {
        let mixedProse = """
        \\documentclass{article}
        \\begin{document}
        We analyze color in prose, whereas British authors analyse colour with \\textcolor{red}{math $color = 1$}.
        \\end{document}
        """

        // 1. UK English (`en_GB`) flags US 'analyze' and 'color', accepting 'analyse' and 'colour' (and ignoring \textcolor & math)
        let ukIssues = LaTeXSpellCheckService.scan(source: mixedProse, language: .ukEnglish)
        let ukWords = Set(ukIssues.map(\.word))
        #expect(ukWords.contains("analyze"))
        #expect(ukWords.contains("color"))
        #expect(!ukWords.contains("analyse"))
        #expect(!ukWords.contains("colour"))
        #expect(ukIssues.first(where: { $0.word == "color" })?.suggestions.first == "colour")

        // 2. US English (`en_US`) flags UK 'analyse' and 'colour', accepting 'analyze' and 'color'
        let usIssues = LaTeXSpellCheckService.scan(source: mixedProse, language: .usEnglish)
        let usWords = Set(usIssues.map(\.word))
        #expect(usWords.contains("analyse"))
        #expect(usWords.contains("colour"))
        #expect(!usWords.contains("analyze"))
        #expect(!usWords.contains("color"))
        #expect(usIssues.first(where: { $0.word == "colour" })?.suggestions.first == "color")

        // 3. Magic `% !TEX spellcheck = en-US` and `% !TEX spellcheck = off` directives
        let suiteName = "com.latexap.tests.magiclang.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = DocumentViewModel(userDefaults: defaults, compileOnInit: false)
        #expect(vm.spellCheckLanguage == .ukEnglish)

        vm.sourceText = """
        % !TEX spellcheck = en-US
        \\documentclass{article}
        \\begin{document}
        American color is valid here, but British colour is flagged.
        \\end{document}
        """
        vm.refreshSpellingIssues()
        #expect(vm.effectiveSpellCheckLanguage == .usEnglish)
        #expect(vm.spellingIssues.map(\.word) == ["colour"])

        vm.sourceText = """
        % !TEX spellcheck = off
        \\documentclass{article}
        \\begin{document}
        Both color and colour are skipped when disabled via magic directive.
        \\end{document}
        """
        vm.refreshSpellingIssues()
        #expect(vm.magicSpellCheckDirective == .disabled)
        #expect(vm.spellingIssues.isEmpty)
    }

    @Test @MainActor func showPDFPreviewTogglePersistsAndControlsAutoSync() throws {
        let suiteName = "com.latexap.tests.pdfpreview.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = DocumentViewModel(userDefaults: defaults, compileOnInit: false)
        #expect(vm.showPDFPreview == true)

        vm.synctexData = SyncTeXData(
            inputs: [1: "/tmp/build/document.tex"],
            boxes: [
                SyncTeXBox(page: 1, inputID: 1, line: 10, xPt: 72, yTopPt: 150, widthPt: 200, heightPt: 12, depthPt: 3)
            ]
        )
        vm.autoSyncPDFToCursorEnabled = true
        vm.forwardSyncBox = nil

        // Hiding PDF Preview persists preference and suppresses Follow Cursor jumps while hidden
        vm.showPDFPreview = false
        #expect(defaults.bool(forKey: "LaTeXaP.showPDFPreview") == false)
        vm.cursorLine = 10
        #expect(vm.forwardSyncBox == nil)

        // Restoring PDF Preview persists `true` and immediately syncs to the active cursor line when Follow Cursor is on
        vm.showPDFPreview = true
        #expect(defaults.bool(forKey: "LaTeXaP.showPDFPreview") == true)
        #expect(vm.forwardSyncBox?.line == 10)

        let reloadedVM = DocumentViewModel(userDefaults: defaults, compileOnInit: false)
        #expect(reloadedVM.showPDFPreview == true)
    }

    @Test @MainActor func autoUpdateDetectionShowsLockDialogSavesOpenFilesAndRecoversUntitledDrafts() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("LaTeXaPAutoUpdateLock-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let suiteName = "com.latexap.tests.autoupdatelock.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let recoveryURL = tempRoot.appendingPathComponent("AutoUpdateDraftRecovery.json")
        let mockUpdate = AppReleaseUpdate(
            latestVersion: "9.9.0",
            tagName: "v9.9.0",
            htmlURL: URL(string: "https://github.com/jameslloyd/LaTeXaP/releases/tag/v9.9.0")!
        )

        // 1. File-backed manuscript: auto-update disabled -> detects update passively without locking editor
        let texURL = tempRoot.appendingPathComponent("paper.tex")
        try "\\documentclass{article}\n\\begin{document}\nInitial\n\\end{document}\n"
            .write(to: texURL, atomically: true, encoding: .utf8)

        let vm = DocumentViewModel(
            userDefaults: defaults,
            autoUpdateDraftRecoveryURL: recoveryURL,
            compileOnInit: false
        )
        #expect(vm.loadDocumentFromDisk(at: texURL))
        vm.autoUpdateEnabled = false
        vm.handleDetectedReleaseUpdate(mockUpdate, startInstallAutomatically: false)
        #expect(vm.availableUpdate == mockUpdate)
        #expect(!vm.isEditorLockedForUpdate)
        #expect(!vm.showAutoUpdateLockDialog)

        // 2. File-backed manuscript + subfile + pending coalesced keystrokes + auto-update enabled:
        //    immediately flushes keystrokes, saves main.tex + subfile to disk, locks editing, and opens dialog!
        #expect(vm.createNewProjectSubfile(
            relativePath: "sections/results.tex",
            initialContent: "\\section{Results}\nSaved before update.\n",
            insertReferenceIntoMain: true
        ))
        vm.activeEditorTarget = .tex
        var pendingKeystrokeBuffer: String? = "\\documentclass{article}\n\\begin{document}\nTyped right before update!\n\\input{sections/results}\n\\end{document}\n"
        vm.registerEditorTextFlushHandler { [weak vm] in
            if let unflushed = pendingKeystrokeBuffer {
                pendingKeystrokeBuffer = nil
                vm?.sourceText = unflushed
            }
        }

        defaults.set(true, forKey: "LaTeXaP.autoUpdateEnabled")
        let autoVM = DocumentViewModel(
            userDefaults: defaults,
            autoUpdateDraftRecoveryURL: recoveryURL,
            compileOnInit: false
        )
        #expect(autoVM.loadDocumentFromDisk(at: texURL))
        #expect(autoVM.createNewProjectSubfile(
            relativePath: "sections/results.tex",
            initialContent: "\\section{Results}\nSaved before update.\n",
            insertReferenceIntoMain: true
        ))
        autoVM.activeEditorTarget = .tex
        pendingKeystrokeBuffer = "\\documentclass{article}\n\\begin{document}\nTyped right before update!\n\\input{sections/results}\n\\end{document}\n"
        autoVM.registerEditorTextFlushHandler { [weak autoVM] in
            if let unflushed = pendingKeystrokeBuffer {
                pendingKeystrokeBuffer = nil
                autoVM?.sourceText = unflushed
            }
        }

        autoVM.handleDetectedReleaseUpdate(mockUpdate, startInstallAutomatically: false)
        #expect(autoVM.isEditorLockedForUpdate == true)
        #expect(autoVM.showAutoUpdateLockDialog == true)
        #expect(autoVM.hasUnsavedBufferEdits == false)
        #expect(autoVM.autoUpdateSavedWorkSummary.contains("paper.tex"))

        let savedMainOnDisk = try String(contentsOf: texURL, encoding: .utf8)
        #expect(savedMainOnDisk.contains("Typed right before update!"))
        let savedSubfileOnDisk = try String(contentsOf: tempRoot.appendingPathComponent("sections/results.tex"), encoding: .utf8)
        #expect(savedSubfileOnDisk.contains("Saved before update."))

        // Postponing unlocks editing and suppresses re-locking for the same version in this session
        autoVM.postponeAutomatedUpdateAndUnlockEditor()
        #expect(autoVM.isEditorLockedForUpdate == false)
        #expect(autoVM.showAutoUpdateLockDialog == false)
        autoVM.handleDetectedReleaseUpdate(mockUpdate, startInstallAutomatically: false)
        #expect(autoVM.isEditorLockedForUpdate == false)

        // 3. Unsaved Untitled draft (`currentFileURL == nil`): snapshots untitled work and restores after relaunch!
        let untitledVM = DocumentViewModel(
            userDefaults: defaults,
            autoUpdateDraftRecoveryURL: recoveryURL,
            compileOnInit: false
        )
        untitledVM.sourceText = "\\documentclass{article}\n\\begin{document}\nUntitled breakthrough theorem.\n\\end{document}"
        untitledVM.managedBibContent = "@article{euler1748, author={Euler, L.}, title={Introductio}, year={1748}}"
        untitledVM.cursorLine = 3
        #expect(untitledVM.currentFileURL == nil)
        #expect(untitledVM.hasUnsavedBufferEdits == true)

        untitledVM.handleDetectedReleaseUpdate(mockUpdate, startInstallAutomatically: false)
        #expect(untitledVM.isEditorLockedForUpdate == true)
        #expect(untitledVM.showAutoUpdateLockDialog == true)
        #expect(fm.fileExists(atPath: recoveryURL.path))
        #expect(untitledVM.autoUpdateSavedWorkSummary.contains("Untitled draft preserved"))

        // Simulate app relaunch after update completes -> untitled work is restored automatically and recovery file cleaned up
        let relaunchedVM = DocumentViewModel(
            userDefaults: defaults,
            autoUpdateDraftRecoveryURL: recoveryURL,
            compileOnInit: false
        )
        #expect(relaunchedVM.sourceText.contains("Untitled breakthrough theorem."))
        #expect(relaunchedVM.managedBibContent.contains("euler1748"))
        #expect(relaunchedVM.cursorLine == 3)
        #expect(relaunchedVM.hasUnsavedBufferEdits == true)
        #expect(!fm.fileExists(atPath: recoveryURL.path))
    }
}
