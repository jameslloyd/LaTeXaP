import AppKit
import Foundation
import SwiftUI

public enum EditorTheme: String, Codable, Sendable, CaseIterable, Identifiable {
    case studioLight
    case solarizedLight
    case sepiaPaper
    case studioDark
    case dracula
    case monokai
    case nord
    case solarizedDark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .studioLight: return "Studio Light"
        case .solarizedLight: return "Solarized Light"
        case .sepiaPaper: return "Sepia Paper"
        case .studioDark: return "Studio Dark"
        case .dracula: return "Dracula"
        case .monokai: return "Monokai Pro"
        case .nord: return "Nord"
        case .solarizedDark: return "Solarized Dark"
        }
    }

    public var shortName: String {
        switch self {
        case .studioLight: return "Light"
        case .solarizedLight: return "Solarized L"
        case .sepiaPaper: return "Sepia"
        case .studioDark: return "Dark"
        case .dracula: return "Dracula"
        case .monokai: return "Monokai"
        case .nord: return "Nord"
        case .solarizedDark: return "Solarized D"
        }
    }

    public var isLight: Bool {
        switch self {
        case .studioLight, .solarizedLight, .sepiaPaper:
            return true
        case .studioDark, .dracula, .monokai, .nord, .solarizedDark:
            return false
        }
    }

    public var iconName: String {
        switch self {
        case .studioLight: return "sun.max.fill"
        case .solarizedLight: return "sun.horizon.fill"
        case .sepiaPaper: return "book.pages.fill"
        case .studioDark: return "moon.fill"
        case .dracula: return "sparkles"
        case .monokai: return "flame.fill"
        case .nord: return "snowflake"
        case .solarizedDark: return "moon.stars.fill"
        }
    }

    public static var lightThemes: [EditorTheme] {
        allCases.filter(\.isLight)
    }

    public static var darkThemes: [EditorTheme] {
        allCases.filter { !$0.isLight }
    }
}

public struct EditorColorPalette: Sendable {
    public let isLight: Bool
    public let editorBackground: NSColor
    public let baseText: NSColor
    public let insertionPoint: NSColor
    public let selectionBackground: NSColor
    public let activeLineBackground: NSColor
    public let ghostText: NSColor
    public let gutterBackground: NSColor
    public let gutterSeparator: NSColor
    public let gutterActiveRowBackground: NSColor
    public let gutterLabel: NSColor
    public let gutterActiveLabel: NSColor

    // LaTeX3 Syntax Tokens
    public let mathColor: NSColor
    public let standardCommandColor: NSColor
    public let environmentCommandColor: NSColor
    public let environmentArgumentColor: NSColor
    public let expl3CommandColor: NSColor
    public let parameterColor: NSColor
    public let commentColor: NSColor

    private static func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> NSColor {
        NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
    }

    public static func palette(for theme: EditorTheme) -> EditorColorPalette {
        switch theme {
        case .studioLight:
            return EditorColorPalette(
                isLight: true,
                editorBackground: srgb(255, 255, 255),
                baseText: srgb(15, 23, 42),
                insertionPoint: srgb(15, 23, 42),
                selectionBackground: srgb(189, 217, 255, 0.65),
                activeLineBackground: srgb(240, 245, 252),
                ghostText: srgb(133, 148, 173),
                gutterBackground: srgb(241, 245, 249),
                gutterSeparator: srgb(209, 217, 230),
                gutterActiveRowBackground: srgb(224, 232, 245),
                gutterLabel: srgb(100, 115, 140),
                gutterActiveLabel: srgb(15, 23, 42),
                mathColor: srgb(10, 115, 102),
                standardCommandColor: srgb(3, 92, 173),
                environmentCommandColor: srgb(28, 64, 194),
                environmentArgumentColor: srgb(181, 69, 8),
                expl3CommandColor: srgb(107, 33, 189),
                parameterColor: srgb(191, 18, 61),
                commentColor: srgb(69, 89, 115)
            )
        case .solarizedLight:
            return EditorColorPalette(
                isLight: true,
                editorBackground: srgb(253, 246, 227), // #FDF6E3
                baseText: srgb(101, 123, 131),         // #657B83
                insertionPoint: srgb(7, 54, 66),       // #073642
                selectionBackground: srgb(211, 203, 183, 0.65),
                activeLineBackground: srgb(238, 232, 213), // #EEE8D5
                ghostText: srgb(147, 161, 161),        // #93A1A1
                gutterBackground: srgb(238, 232, 213), // #EEE8D5
                gutterSeparator: srgb(215, 208, 189),
                gutterActiveRowBackground: srgb(226, 219, 198),
                gutterLabel: srgb(147, 161, 161),
                gutterActiveLabel: srgb(7, 54, 66),
                mathColor: srgb(42, 161, 152),         // #2AA198 cyan
                standardCommandColor: srgb(38, 139, 210), // #268BD2 blue
                environmentCommandColor: srgb(133, 153, 0), // #859900 green
                environmentArgumentColor: srgb(203, 75, 22), // #CB4B16 orange
                expl3CommandColor: srgb(108, 113, 196), // #6C71C4 violet
                parameterColor: srgb(211, 54, 130),    // #D33682 magenta
                commentColor: srgb(147, 161, 161)      // #93A1A1
            )
        case .sepiaPaper:
            return EditorColorPalette(
                isLight: true,
                editorBackground: srgb(250, 244, 232), // #FAF4E8
                baseText: srgb(44, 34, 30),            // #2C221E
                insertionPoint: srgb(44, 34, 30),
                selectionBackground: srgb(219, 198, 168, 0.65),
                activeLineBackground: srgb(242, 233, 216), // #F2E9D8
                ghostText: srgb(154, 140, 124),
                gutterBackground: srgb(243, 235, 220),
                gutterSeparator: srgb(222, 210, 190),
                gutterActiveRowBackground: srgb(233, 222, 202),
                gutterLabel: srgb(135, 120, 105),
                gutterActiveLabel: srgb(44, 34, 30),
                mathColor: srgb(20, 108, 84),          // deep forest green
                standardCommandColor: srgb(28, 78, 148), // classic navy
                environmentCommandColor: srgb(122, 46, 14), // warm sienna
                environmentArgumentColor: srgb(176, 82, 12), // rich ochre
                expl3CommandColor: srgb(104, 42, 146), // plum
                parameterColor: srgb(168, 28, 48),     // carmine
                commentColor: srgb(126, 113, 98)       // warm taupe
            )
        case .studioDark:
            return EditorColorPalette(
                isLight: false,
                editorBackground: srgb(13, 18, 23),
                baseText: srgb(240, 245, 252),
                insertionPoint: NSColor.white,
                selectionBackground: srgb(46, 92, 166, 0.65),
                activeLineBackground: srgb(26, 33, 48),
                ghostText: srgb(115, 133, 158),
                gutterBackground: srgb(22, 27, 34),
                gutterSeparator: srgb(51, 61, 77),
                gutterActiveRowBackground: srgb(36, 46, 64),
                gutterLabel: srgb(140, 158, 184),
                gutterActiveLabel: srgb(242, 247, 255),
                mathColor: srgb(87, 219, 199),
                standardCommandColor: srgb(120, 194, 255),
                environmentCommandColor: srgb(166, 184, 255),
                environmentArgumentColor: srgb(255, 173, 89),
                expl3CommandColor: srgb(214, 166, 255),
                parameterColor: srgb(255, 122, 148),
                commentColor: srgb(148, 168, 191)
            )
        case .dracula:
            return EditorColorPalette(
                isLight: false,
                editorBackground: srgb(40, 42, 54),    // #282A36
                baseText: srgb(248, 248, 242),         // #F8F8F2
                insertionPoint: srgb(255, 121, 198),   // #FF79C6
                selectionBackground: srgb(68, 71, 90, 0.85), // #44475A
                activeLineBackground: srgb(52, 55, 70), // #343746
                ghostText: srgb(118, 131, 168),
                gutterBackground: srgb(33, 34, 44),    // #21222C
                gutterSeparator: srgb(68, 71, 90),
                gutterActiveRowBackground: srgb(52, 55, 70),
                gutterLabel: srgb(98, 114, 164),       // #6272A4
                gutterActiveLabel: srgb(248, 248, 242),
                mathColor: srgb(241, 250, 140),        // #F1FA8C yellow
                standardCommandColor: srgb(139, 233, 253), // #8BE9FD cyan
                environmentCommandColor: srgb(255, 121, 198), // #FF79C6 pink
                environmentArgumentColor: srgb(80, 250, 123), // #50FA7B green
                expl3CommandColor: srgb(189, 147, 249), // #BD93F9 purple
                parameterColor: srgb(255, 184, 108),   // #FFB86C orange
                commentColor: srgb(98, 114, 164)       // #6272A4
            )
        case .monokai:
            return EditorColorPalette(
                isLight: false,
                editorBackground: srgb(39, 40, 34),    // #272822
                baseText: srgb(248, 248, 242),         // #F8F8F2
                insertionPoint: srgb(248, 248, 240),
                selectionBackground: srgb(73, 72, 62, 0.85), // #49483E
                activeLineBackground: srgb(52, 53, 45), // #34352D
                ghostText: srgb(138, 135, 118),
                gutterBackground: srgb(31, 32, 27),    // #1F201B
                gutterSeparator: srgb(62, 61, 50),
                gutterActiveRowBackground: srgb(52, 53, 45),
                gutterLabel: srgb(144, 144, 138),
                gutterActiveLabel: srgb(248, 248, 242),
                mathColor: srgb(230, 219, 116),        // #E6DB74 yellow
                standardCommandColor: srgb(102, 217, 239), // #66D9EF cyan
                environmentCommandColor: srgb(249, 38, 114), // #F92672 pink
                environmentArgumentColor: srgb(166, 226, 46), // #A6E22E green
                expl3CommandColor: srgb(174, 129, 255), // #AE81FF purple
                parameterColor: srgb(253, 151, 31),    // #FD971F orange
                commentColor: srgb(117, 113, 94)       // #75715E
            )
        case .nord:
            return EditorColorPalette(
                isLight: false,
                editorBackground: srgb(46, 52, 64),    // #2E3440
                baseText: srgb(216, 222, 233),         // #D8DEE9
                insertionPoint: srgb(136, 192, 208),   // #88C0D0
                selectionBackground: srgb(67, 76, 94, 0.85), // #434C5E
                activeLineBackground: srgb(59, 66, 82), // #3B4252
                ghostText: srgb(123, 136, 161),
                gutterBackground: srgb(39, 44, 54),    // #272C36
                gutterSeparator: srgb(67, 76, 94),
                gutterActiveRowBackground: srgb(59, 66, 82),
                gutterLabel: srgb(129, 161, 193),
                gutterActiveLabel: srgb(236, 239, 244),
                mathColor: srgb(163, 190, 140),        // #A3BE8C aurora green
                standardCommandColor: srgb(136, 192, 208), // #88C0D0 frost cyan
                environmentCommandColor: srgb(129, 161, 193), // #81A1C1 frost blue
                environmentArgumentColor: srgb(235, 203, 139), // #EBCB8B aurora yellow
                expl3CommandColor: srgb(180, 142, 173), // #B48EAD aurora purple
                parameterColor: srgb(208, 135, 112),   // #D08770 aurora orange
                commentColor: srgb(123, 136, 161)      // #7B88A1
            )
        case .solarizedDark:
            return EditorColorPalette(
                isLight: false,
                editorBackground: srgb(0, 43, 54),     // #002B36
                baseText: srgb(147, 161, 161),         // #93A1A1
                insertionPoint: srgb(253, 246, 227),   // #FDF6E3
                selectionBackground: srgb(7, 54, 66, 0.90), // #073642
                activeLineBackground: srgb(7, 54, 66), // #073642
                ghostText: srgb(88, 110, 117),         // #586E75
                gutterBackground: srgb(0, 35, 44),     // #00232C
                gutterSeparator: srgb(18, 72, 86),
                gutterActiveRowBackground: srgb(7, 54, 66),
                gutterLabel: srgb(88, 110, 117),
                gutterActiveLabel: srgb(238, 232, 213),
                mathColor: srgb(42, 161, 152),         // #2AA198 cyan
                standardCommandColor: srgb(38, 139, 210), // #268BD2 blue
                environmentCommandColor: srgb(133, 153, 0), // #859900 green
                environmentArgumentColor: srgb(203, 75, 22), // #CB4B16 orange
                expl3CommandColor: srgb(108, 113, 196), // #6C71C4 violet
                parameterColor: srgb(211, 54, 130),    // #D33682 magenta
                commentColor: srgb(101, 123, 131)      // #657B83
            )
        }
    }
}

public enum FontFileFormat: String, Codable, Sendable, CaseIterable {
    case ttf
    case otf
    case ttc

    public static func from(url: URL) -> FontFileFormat? {
        FontFileFormat(rawValue: url.pathExtension.lowercased())
    }

    public var fontspecExtension: String {
        ".\(rawValue)"
    }

    public var displayBadge: String {
        rawValue.uppercased()
    }
}

public enum LaTeXFontRole: String, Codable, Sendable, CaseIterable, Identifiable {
    case main
    case sans
    case mono
    case customFamily

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .main: return "Main (Serif)"
        case .sans: return "Sans-Serif"
        case .mono: return "Monospace"
        case .customFamily: return "Custom Family"
        }
    }

    public var latexCommand: String {
        switch self {
        case .main: return "\\setmainfont"
        case .sans: return "\\setsansfont"
        case .mono: return "\\setmonofont"
        case .customFamily: return "\\newfontfamily"
        }
    }
}

public struct CustomFontRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var displayName: String
    public let familyName: String
    public let postScriptName: String
    public let styleName: String
    public let fileName: String
    public let format: FontFileFormat
    public let isMonospace: Bool
    public let fileSizeBytes: Int64
    public let addedAt: Date

    public init(
        id: UUID = UUID(),
        displayName: String,
        familyName: String,
        postScriptName: String,
        styleName: String,
        fileName: String,
        format: FontFileFormat,
        isMonospace: Bool,
        fileSizeBytes: Int64,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.familyName = familyName
        self.postScriptName = postScriptName
        self.styleName = styleName
        self.fileName = fileName
        self.format = format
        self.isMonospace = isMonospace
        self.fileSizeBytes = fileSizeBytes
        self.addedAt = addedAt
    }
}

public struct FontLibraryManifest: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var fonts: [CustomFontRecord]

    public init(schemaVersion: Int = 1, fonts: [CustomFontRecord] = []) {
        self.schemaVersion = schemaVersion
        self.fonts = fonts
    }
}

public struct CTANFontPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let packageName: String
    public let options: String
    public let classification: String
    public let description: String
    public let usepackageStatement: String

    public init(
        id: String,
        name: String,
        packageName: String,
        options: String = "",
        classification: String,
        description: String,
        usepackageStatement: String? = nil
    ) {
        self.id = id
        self.name = name
        self.packageName = packageName
        self.options = options
        self.classification = classification
        self.description = description
        if let usepackageStatement {
            self.usepackageStatement = usepackageStatement
        } else if options.isEmpty {
            self.usepackageStatement = "\\usepackage{\(packageName)}"
        } else {
            self.usepackageStatement = "\\usepackage[\(options)]{\(packageName)}"
        }
    }
}

public enum FontImportError: LocalizedError, Equatable, Sendable {
    case unsupportedFormat(String)
    case fileNotFound(String)
    case invalidOrCorruptFont(String)
    case duplicateFont(String)
    case storageFailure(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let extOrName):
            return "Unsupported font format (\(extOrName)). Tectonic (XeTeX) and macOS require .ttf, .otf, or .ttc font files."
        case .fileNotFound(let name):
            return "Font file not found: '\(name)'."
        case .invalidOrCorruptFont(let name):
            return "Could not load '\(name)'. The file appears corrupted, incomplete, or unreadable."
        case .duplicateFont(let name):
            return "Font '\(name)' is already in your custom font library."
        case .storageFailure(let detail):
            return "Storage error: \(detail)"
        }
    }
}
