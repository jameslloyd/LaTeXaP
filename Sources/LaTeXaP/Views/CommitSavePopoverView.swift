import AppKit
import SwiftUI

private enum CommitPopoverFocus: Hashable {
    case messageField
}

@MainActor
private final class CommitSavePopoverUIState: ObservableObject {
    @Published var localStatusMessage: String? = nil
}

public struct CommitSavePopoverView: View {
    @ObservedObject var viewModel: DocumentViewModel
    public let isModalSheet: Bool
    @StateObject private var uiState = CommitSavePopoverUIState()
    @FocusState private var focusedField: CommitPopoverFocus?

    private let quickPrefixes: [String] = ["Draft:", "Revisions:", "Citations:", "Figures:", "Final:"]

    public init(viewModel: DocumentViewModel, isModalSheet: Bool = false) {
        self.viewModel = viewModel
        self.isModalSheet = isModalSheet
    }

    private var subjectLineCharCount: Int {
        let firstLine = viewModel.commitMessageDraft
            .components(separatedBy: .newlines)
            .first ?? ""
        return firstLine.count
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow

            if !viewModel.commitDiffSemanticBadges.isEmpty {
                semanticBadgesRow
            }

            Divider()

            changedFilesSection

            commitMessageEditorSection

            if shouldShowOnDeviceModelSetupCard {
                onDeviceModelSetupCard
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle(
                    "Push to GitHub (origin/\(viewModel.activeRepo?.branch ?? "main"))",
                    isOn: $viewModel.commitPushImmediately
                )
                .font(.subheadline)

                Toggle(
                    "Suggest commit message dialog on Save (⌘S)",
                    isOn: $viewModel.suggestCommitDialogOnSave
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if case .failed(let message) = viewModel.gitSyncState {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            } else if let statusMsg = uiState.localStatusMessage {
                Label(statusMsg, systemImage: "info.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            footerActionsRow
        }
        .padding(isModalSheet ? 18 : 14)
        .frame(width: isModalSheet ? 480 : 410)
        .onAppear {
            uiState.localStatusMessage = nil
            focusedField = .messageField
        }
    }

    // MARK: - Subviews

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "sparkles.rectangle.stack.fill")
                .font(.title3)
                .foregroundStyle(.blue)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Save & Commit Project")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    Text(viewModel.activeProject?.displayName ?? "No Active Project")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let branch = viewModel.activeRepo?.branch {
                        Text("• \(branch)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer()

            suggestionSourcePill
        }
    }

    @ViewBuilder
    private var suggestionSourcePill: some View {
        if viewModel.isGeneratingCommitSuggestion {
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("AI suggesting…")
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.purple.opacity(0.14))
            .foregroundStyle(.purple)
            .clipShape(Capsule())
            .accessibilityLabel("Generating commit message suggestion locally")
        } else if let badge = viewModel.commitSuggestionEngineBadge {
            HStack(spacing: 4) {
                Image(systemName: viewModel.commitSuggestionIsFromLLM ? "sparkles" : "doc.text.magnifyingglass")
                    .font(.caption2)
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                (viewModel.commitSuggestionIsFromLLM ? Color.teal : Color.secondary)
                    .opacity(0.14)
            )
            .foregroundStyle(viewModel.commitSuggestionIsFromLLM ? Color.teal : Color.secondary)
            .clipShape(Capsule())
            .help(viewModel.commitSuggestionIsFromLLM
                ? "Generated locally on your Mac — project diffs never leave this device."
                : "Generated instantly from LaTeX section & BibTeX diff analysis.")
        }
    }

    private var semanticBadgesRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(viewModel.commitDiffSemanticBadges, id: \.self) { chip in
                    Text(chip)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Detected changes: \(viewModel.commitDiffSemanticBadges.joined(separator: ", "))")
    }

    private var changedFilesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Changed Files (\(viewModel.pendingProjectChanges.count))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if viewModel.pendingProjectChanges.isEmpty {
                Text("No uncommitted file changes detected in this project.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(NSColor.controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(viewModel.pendingProjectChanges) { change in
                            HStack(spacing: 6) {
                                Image(systemName: iconName(for: change.status))
                                    .font(.caption)
                                    .foregroundStyle(statusColor(for: change.status))
                                    .accessibilityHidden(true)

                                Text(change.fileName)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .lineLimit(1)

                                Spacer()

                                Text(change.statusLabel)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(statusColor(for: change.status).opacity(0.14))
                                    .foregroundStyle(statusColor(for: change.status))
                                    .clipShape(Capsule())
                            }
                            .help(change.relativePath)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(change.fileName), \(change.statusLabel)")
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 96)
                .background(Color(NSColor.controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private var commitMessageEditorSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Suggested Commit Message")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Text("\(subjectLineCharCount)/72")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(subjectLineCharCount > 72 ? Color.orange : Color.secondary)
                    .help("Recommended Git commit subject length is 72 characters or fewer")

                Button {
                    viewModel.regenerateCommitMessageSuggestion()
                    focusedField = .messageField
                } label: {
                    Label("Regenerate", systemImage: "sparkles")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(viewModel.isGeneratingCommitSuggestion || viewModel.pendingProjectChanges.isEmpty)
                .help("Regenerate commit message suggestion from the current LaTeX diff")
            }

            TextField(
                "Describe your changes",
                text: $viewModel.commitMessageDraft,
                prompt: Text(viewModel.defaultCommitMessagePreview),
                axis: .vertical
            )
            .textFieldStyle(.roundedBorder)
            .lineLimit(2...4)
            .focused($focusedField, equals: .messageField)
            .accessibilityLabel("Suggested commit message")
            .accessibilityHint("Edit the suggested commit message or press Command-Return to commit")

            HStack(spacing: 5) {
                ForEach(quickPrefixes, id: \.self) { prefix in
                    Button(prefix) {
                        applyQuickPrefix(prefix)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .accessibilityLabel("Prefix commit message with \(prefix)")
                }
            }
        }
    }

    private var shouldShowOnDeviceModelSetupCard: Bool {
        guard viewModel.isAppleSiliconLocalLLMSupported,
              viewModel.localLLMBackendPreference != .heuristicOnly else {
            return false
        }
        if viewModel.localLLMInstallState.isInstalling {
            return true
        }
        if case .failed = viewModel.localLLMInstallState {
            return true
        }
        return !viewModel.hasActiveLocalLLMBackend
    }

    private var onDeviceModelSetupCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            if case .installing(let progress, let desc) = viewModel.localLLMInstallState {
                HStack {
                    Image(systemName: "cpu.fill")
                        .foregroundStyle(.teal)
                    Text(desc)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Button("Cancel") {
                        viewModel.cancelGGUFModelInstall()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
                ProgressView(value: min(max(progress, 0.0), 1.0))
                    .progressViewStyle(.linear)
            } else {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "cpu.fill")
                        .foregroundStyle(.teal)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("On-Device Apple Silicon LLM (Optional)")
                            .font(.caption.weight(.semibold))
                        Text("Download a compact open-source Metal model once for richer commit summaries (100% offline).")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                HStack(spacing: 8) {
                    Picker("Model", selection: $viewModel.selectedGGUFModelPreset) {
                        ForEach(LocalGGUFModelPreset.allCases) { preset in
                            Text("\(preset.shortName) (\(preset.approxSizeLabel))")
                                .tag(preset)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)

                    Button {
                        viewModel.installSelectedGGUFModel()
                    } label: {
                        Label("Download", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if case .failed(let errMsg) = viewModel.localLLMInstallState {
                    Text(errMsg)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }
        }
        .padding(9)
        .background(Color.teal.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }

    private var footerActionsRow: some View {
        HStack {
            if viewModel.gitSyncState.isBusy {
                ProgressView().controlSize(.small)
            }

            Spacer()

            Button("Cancel") {
                viewModel.dismissCommitSuggestionDialog()
            }
            .keyboardShortcut(.cancelAction)

            Button(viewModel.commitPushImmediately ? "Commit & Push" : "Save & Commit") {
                Task { await commitNow() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.gitSyncState.isBusy || viewModel.activeProject == nil)
            .keyboardShortcut(.return, modifiers: [.command])
        }
    }

    // MARK: - Actions

    private func applyQuickPrefix(_ prefix: String) {
        let trimmed = viewModel.commitMessageDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            viewModel.commitMessageDraft = "\(prefix) "
        } else {
            var cleaned = trimmed
            for existing in quickPrefixes where cleaned.hasPrefix(existing) {
                cleaned = cleaned.dropFirst(existing.count).trimmingCharacters(in: .whitespaces)
                break
            }
            viewModel.commitMessageDraft = cleaned.isEmpty ? "\(prefix) " : "\(prefix) \(cleaned)"
        }
        focusedField = .messageField
    }

    private func commitNow() async {
        viewModel.dismissCommitSuggestionDialog()
        await viewModel.saveAndCommitCurrentProject(
            customMessage: viewModel.commitMessageDraft,
            pushImmediately: viewModel.commitPushImmediately
        )

        if let summary = viewModel.repoStatusMessage ?? viewModel.lastCommitSummary {
            NSAccessibility.post(
                element: NSApp as Any,
                notification: .announcementRequested,
                userInfo: [.announcement: summary]
            )
        }

        if viewModel.isInGitConflictState {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                viewModel.showProjectHistorySheet = true
            }
        }
    }

    private func iconName(for status: String) -> String {
        switch status {
        case "A", "??": return "plus.circle.fill"
        case "D": return "minus.circle.fill"
        case "R": return "arrow.right.circle.fill"
        case "U": return "exclamationmark.triangle.fill"
        default: return "pencil.circle.fill"
        }
    }

    private func statusColor(for status: String) -> Color {
        switch status {
        case "A", "??": return .green
        case "D": return .red
        case "R": return .blue
        case "U": return .orange
        default: return .orange
        }
    }
}
