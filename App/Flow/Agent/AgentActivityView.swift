import SwiftUI

/// Shows what Flow's Claude session is doing. Without this the Revise button
/// would look like it did nothing for thirty seconds.
struct AgentActivityView: View {

    @Environment(ClaudeSession.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if case .failed(let message) = session.state {
                failure(message)
            } else if !session.transcript.isEmpty {
                transcript
            }
            footer
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Claude activity")
    }

    private var header: some View {
        HStack(spacing: 8) {
            switch session.state {
            case .starting, .working:
                ProgressView().controlSize(.small)
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .idle:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            Text(statusText).font(.body.weight(.medium))
            Spacer()
            if session.isRunning {
                Button("Stop") { session.stop() }
                    .buttonStyle(.borderless)
            }
        }
    }

    private var statusText: String {
        switch session.state {
        case .idle: return "Claude finished"
        case .starting: return "Starting Claude"
        case .working(let what): return what
        case .failed: return "Claude could not finish"
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message)
                .font(.callout)
                .textSelection(.enabled)
            if message.contains("could not find") {
                Text("Set the path in Settings, or run scripts/install.sh.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(session.transcript) { entry in
                        HStack(alignment: .top, spacing: 6) {
                            if entry.isTool {
                                Image(systemName: "wrench.and.screwdriver")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(entry.text)
                                .font(entry.isTool ? .caption : .callout)
                                .foregroundStyle(entry.isTool ? .secondary : .primary)
                                .textSelection(.enabled)
                        }
                        .id(entry.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 200)
            .onChange(of: session.transcript.count) {
                if let last = session.transcript.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        HStack(spacing: 10) {
            if let cost = session.lastCostUSD {
                Label(cost.formatted(.currency(code: "USD").precision(.fractionLength(3))),
                      systemImage: "dollarsign.circle")
            }
            if let duration = session.lastDurationMS {
                Label("\(duration / 1000)s", systemImage: "clock")
            }
            if !session.deniedTools.isEmpty {
                // Expected: the session is read-only by design.
                Label("Blocked: \(session.deniedTools.joined(separator: ", "))",
                      systemImage: "hand.raised")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
