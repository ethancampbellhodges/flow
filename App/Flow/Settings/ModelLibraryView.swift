import SwiftUI

/// Pick the voice model, download others, and reclaim the disk.
///
/// Installed models can be selected outright; the rest download first. Nothing
/// is hidden: every row states its size, and the ratings come from
/// measurements on this machine rather than published claims.
struct ModelLibraryView: View {

    @Environment(Narrator.self) private var narrator
    @Environment(\.dismiss) private var dismiss
    @State private var orphanedBytes: Int64 = 0

    private var models: [SpeechModel] { SpeechModel.all }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("Recommended", [SpeechModel.recommended])
                    section("Other Models", models.filter { $0.id != SpeechModel.recommended.id })
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(width: 620, height: 560)
        .task {
            narrator.refreshModelStates()
            orphanedBytes = narrator.orphanedModelFiles().bytes
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Model Library").font(.title2.weight(.semibold))
                Text("Select an installed model to use it, or download another for local speech.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(20)
    }

    private func section(_ title: String, _ items: [SpeechModel]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, model in
                    if index > 0 { Divider().padding(.leading, 44) }
                    ModelRow(model: model)
                }
            }
            .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if orphanedBytes > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "trash")
                        .foregroundStyle(.secondary)
                    Text("\(byteText(orphanedBytes)) left over from a model Flow no longer uses.")
                        .font(.caption)
                    Button("Reclaim") {
                        narrator.removeOrphanedModelFiles()
                        orphanedBytes = narrator.orphanedModelFiles().bytes
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    Spacer()
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "lock.shield")
                    .foregroundStyle(.secondary)
                Text("Models run locally on your Mac. Downloads are stored on this device.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func byteText(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

struct ModelRow: View {

    let model: SpeechModel

    @Environment(Narrator.self) private var narrator
    @State private var confirmingDelete = false

    private var state: ModelState { narrator.state(of: model) }
    private var isSelected: Bool { narrator.choice == model.engine }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            statusIcon
            details
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture { selectIfPossible() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(isInstalled ? "Use this model" : "Download this model")
    }

    // MARK: Pieces

    @ViewBuilder
    private var statusIcon: some View {
        switch state {
        case _ where isSelected:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.tint)
                .font(.title3)
        case .installed, .builtIn:
            Image(systemName: "circle")
                .foregroundStyle(.tertiary)
                .font(.title3)
        case .downloading:
            ProgressView().controlSize(.small).frame(width: 20)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
                .font(.title3)
        case .notInstalled:
            Image(systemName: "arrow.down.circle")
                .foregroundStyle(.secondary)
                .font(.title3)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(model.name).font(.body.weight(.medium))
                if let badge = model.badge {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.tint.opacity(0.18), in: Capsule())
                        .foregroundStyle(.tint)
                }
            }
            HStack(spacing: 14) {
                Text(model.languages)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Rating(label: "Quality", filled: model.quality)
                Rating(label: "Speed", filled: model.speed)
            }
            if case .downloading(let fraction, let message) = state {
                ProgressView(value: max(fraction, 0.02)) {
                    Text(message).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: 260)
            } else if case .failed(let message) = state {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            } else if isSelected {
                Text(model.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var trailing: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(sizeText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            switch state {
            case _ where isSelected:
                Text("In Use").font(.caption.weight(.medium)).foregroundStyle(.tint)
            case .builtIn, .installed:
                Button("Use") { selectIfPossible() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            case .notInstalled, .failed:
                Button("Download") {
                    Task { await narrator.download(model) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            case .downloading:
                Text("Downloading").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 92, alignment: .trailing)

        // Only an installed model that is not speaking can be removed, so the
        // app can never be left with no voice.
        Menu {
            if case .installed = state, !isSelected {
                Button("Delete Model", role: .destructive) { confirmingDelete = true }
            }
            Button("Show in Finder") { revealInFinder() }
                .disabled(!isInstalled || model.isBuiltIn)
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 24)
        .opacity(model.isBuiltIn ? 0 : 1)
        .disabled(model.isBuiltIn)
        .confirmationDialog(
            "Delete \(model.name)?",
            isPresented: $confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { narrator.delete(model) }
        } message: {
            Text("Frees \(sizeText) on this Mac. You can download it again later.")
        }
    }

    // MARK: Helpers

    private var isInstalled: Bool {
        switch state {
        case .installed, .builtIn: return true
        default: return false
        }
    }

    private var sizeText: String {
        switch state {
        case .builtIn: return "Built in"
        case .installed(let bytes): return format(bytes)
        default: return model.approximateBytes > 0 ? format(model.approximateBytes) : "—"
        }
    }

    private func format(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = bytes > 1_000_000_000 ? [.useGB] : [.useMB]
        return formatter.string(fromByteCount: bytes)
    }

    private func selectIfPossible() {
        guard !isSelected else { return }
        if isInstalled {
            Task { await narrator.use(model.engine) }
        } else if case .notInstalled = state {
            Task { await narrator.download(model) }
        }
    }

    private func revealInFinder() {
        guard let directory = model.directory(in: narrator.paths) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([directory])
    }

    private var accessibilityLabel: String {
        var parts = [model.name, model.languages]
        parts.append("quality \(model.quality) of 5")
        parts.append("speed \(model.speed) of 5")
        parts.append(sizeText)
        if isSelected { parts.append("in use") }
        else if isInstalled { parts.append("installed") }
        else if case .downloading(_, let message) = state { parts.append(message) }
        else { parts.append("not installed") }
        return parts.joined(separator: ", ")
    }
}

/// The five-dot rating from the reference design.
struct Rating: View {
    let label: String
    let filled: Int

    var body: some View {
        HStack(spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { index in
                    Circle()
                        .fill(index < filled ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .frame(width: 6, height: 6)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(filled) of 5")
    }
}
