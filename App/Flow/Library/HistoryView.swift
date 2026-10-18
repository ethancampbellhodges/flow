import SwiftUI
import FlowCore
import AppKit

/// Everything that ever happened to a plan, newest first, read from the plan
/// folder's `history.jsonl`.
struct HistoryView: View {

    let planID: UUID

    @Environment(PlanLibrary.self) private var library
    @State private var expanded = false

    private var entries: [HistoryEntry] { library.history(of: planID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("History").font(.headline)
                Text("\(entries.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let url = library.folderURL(of: planID) {
                    Button("Show in Finder", systemImage: "folder") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help(url.path)
                }
            }

            ForEach(shown) { entry in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: icon(for: entry.kind))
                        .foregroundStyle(colour(for: entry.kind))
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.summary).font(.callout)
                        if let detail = entry.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer()
                    Text(entry.at, format: .dateTime.month().day().hour().minute())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .accessibilityElement(children: .combine)
            }

            if entries.count > collapsedCount {
                Button(expanded ? "Show less" : "Show all \(entries.count)") {
                    withAnimation { expanded.toggle() }
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }

    private let collapsedCount = 6
    private var shown: [HistoryEntry] {
        expanded ? entries : Array(entries.prefix(collapsedCount))
    }

    private func icon(for kind: HistoryEntry.Kind) -> String {
        switch kind {
        case .created: return "sparkles"
        case .revised: return "arrow.triangle.2.circlepath"
        case .slideAdded: return "plus.rectangle"
        case .slideChanged: return "pencil"
        case .slideRemoved: return "minus.rectangle"
        case .commentAdded: return "bubble.left"
        case .commentAnswered: return "arrow.turn.down.right"
        case .commentReopened: return "arrow.uturn.backward"
        case .commentResolved: return "checkmark.circle"
        case .commentOrphaned: return "exclamationmark.triangle"
        case .commentDeleted: return "trash"
        case .archived: return "archivebox"
        case .unarchived: return "tray.and.arrow.up"
        }
    }

    private func colour(for kind: HistoryEntry.Kind) -> Color {
        switch kind {
        case .created, .slideAdded: return .green
        case .revised, .slideChanged: return .orange
        case .commentOrphaned: return .red
        case .commentResolved: return .green
        case .slideRemoved, .commentDeleted, .archived: return .secondary
        default: return .accentColor
        }
    }
}
