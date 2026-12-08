import AppKit
import SwiftUI

@MainActor
private final class BibEntryEditorUIState: ObservableObject {
    @Published var entryType: String
    @Published var citationKey: String
    @Published var title: String
    @Published var author: String
    @Published var year: String
    @Published var venue: String
    @Published var doi: String
    @Published var validationMessage: String?

    init(existing: BibEntry?) {
        if let existing {
            self.entryType = BibliographyService.supportedEntryTypes.contains(existing.entryType.lowercased())
                ? existing.entryType.lowercased()
                : "article"
            self.citationKey = existing.key
            self.title = existing.title == "Untitled" ? "" : existing.title
            self.author = existing.author == "Unknown Author" ? "" : existing.author
            self.year = existing.year
            self.venue = existing.venue
            self.doi = existing.doi
        } else {
            self.entryType = "article"
            self.citationKey = ""
            self.title = ""
            self.author = ""
            self.year = String(Calendar.current.component(.year, from: Date()))
            self.venue = ""
            self.doi = ""
        }
    }
}

public struct BibEntryEditorSheetView: View {
    @ObservedObject var viewModel: DocumentViewModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var uiState: BibEntryEditorUIState

    private let originalKey: String?

    public init(viewModel: DocumentViewModel) {
        self.viewModel = viewModel
        let existing = viewModel.editingBibEntry
        self.originalKey = existing?.key
        self._uiState = StateObject(wrappedValue: BibEntryEditorUIState(existing: existing))
    }

    private var previewEntry: BibEntry {
        let resolvedKey = uiState.citationKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? suggestedCitationKey
            : uiState.citationKey
        return BibliographyService.buildEntry(
            key: resolvedKey,
            entryType: uiState.entryType,
            title: uiState.title,
            author: uiState.author,
            year: uiState.year,
            venue: uiState.venue,
            doi: uiState.doi
        )
    }

    private var suggestedCitationKey: String {
        let firstAuthorFamily = uiState.author
            .components(separatedBy: " and ")
            .first?
            .split(separator: " ")
            .last
            .map(String.init)?
            .lowercased() ?? "author"
        let cleanYear = uiState.year.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "2026" : uiState.year
        let firstTitleWord = uiState.title
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .first { $0.count >= 4 } ?? "paper"
        let base = AcademicSanitizer.sanitizeIdentifier("\(firstAuthorFamily)\(cleanYear)\(firstTitleWord)", fallback: "ref\(cleanYear)")
        let existingKeys = Set(viewModel.bibEntries.map(\.key).filter { $0 != originalKey })
        return BibliographyService.uniqueCitationKey(base: base, existingKeys: existingKeys)
    }

    private var venueFieldLabel: String {
        switch uiState.entryType {
        case "inproceedings":
            return "Conference / Booktitle"
        case "book", "incollection":
            return "Publisher / Booktitle"
        case "phdthesis", "mastersthesis":
            return "School / Institution"
        default:
            return "Journal / Venue"
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(
                    originalKey == nil ? "Add Bibliography Entry" : "Edit Bibliography Entry",
                    systemImage: originalKey == nil ? "plus.rectangle.on.folder" : "pencil.and.list.clipboard"
                )
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close BibTeX entry editor")
            }

            Divider()

            Form {
                HStack(spacing: 12) {
                    Picker("Entry Type", selection: $uiState.entryType) {
                        ForEach(BibliographyService.supportedEntryTypes, id: \.self) { type in
                            Text("@\(type)").tag(type)
                        }
                    }
                    .frame(maxWidth: 220)

                    HStack(spacing: 6) {
                        TextField("Citation Key (e.g. smith2026latex)", text: $uiState.citationKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                        Button("Auto Key") {
                            uiState.citationKey = suggestedCitationKey
                        }
                        .controlSize(.small)
                        .help("Generate a unique citation key from author, year, and title")
                    }
                }

                TextField("Title", text: $uiState.title, prompt: Text("Paper, book, or resource title"))
                    .textFieldStyle(.roundedBorder)

                TextField("Author(s)", text: $uiState.author, prompt: Text("Jane Doe and John Smith"))
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 12) {
                    TextField(venueFieldLabel, text: $uiState.venue, prompt: Text("Journal, conference, or publisher"))
                        .textFieldStyle(.roundedBorder)

                    TextField("Year", text: $uiState.year, prompt: Text("2026"))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                }

                TextField("DOI / URL (optional)", text: $uiState.doi, prompt: Text("10.1145/..."))
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("GENERATED BIBTEX PREVIEW")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        viewModel.activeEditorTarget = .bib
                        dismiss()
                    } label: {
                        Label("Open Raw .bib in Editor", systemImage: "doc.plaintext")
                            .font(.caption2)
                    }
                    .buttonStyle(.borderless)
                }

                ScrollView {
                    Text(previewEntry.rawBibTeX)
                        .font(.system(size: 11.5, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                }
                .frame(height: 115)
                .background(Color(NSColor.textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                )
            }

            if let msg = uiState.validationMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack {
                if let existingKey = originalKey {
                    Button(role: .destructive) {
                        _ = viewModel.deleteBibEntry(key: existingKey)
                        dismiss()
                    } label: {
                        Label("Delete Entry", systemImage: "trash")
                    }
                }

                Spacer()

                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(originalKey == nil ? "Add Entry" : "Save Changes") {
                    saveAndClose()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 520)
    }

    private func saveAndClose() {
        let trimmedTitle = uiState.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            uiState.validationMessage = "Please enter a title for this bibliography entry."
            return
        }
        let resolvedKey = uiState.citationKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? suggestedCitationKey
            : uiState.citationKey
        let built = BibliographyService.buildEntry(
            key: resolvedKey,
            entryType: uiState.entryType,
            title: trimmedTitle,
            author: uiState.author,
            year: uiState.year,
            venue: uiState.venue,
            doi: uiState.doi
        )
        _ = viewModel.saveBibEntry(built, originalKey: originalKey)
        dismiss()
    }
}
