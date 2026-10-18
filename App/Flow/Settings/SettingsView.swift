import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            SpeechSettings().tabItem { Label("Speech", systemImage: "speaker.wave.2") }
            PresentationSettings().tabItem { Label("Presentation", systemImage: "rectangle.on.rectangle") }
            ClaudeSettings().tabItem { Label("Claude", systemImage: "sparkles") }
        }
        .frame(width: 480)
    }
}

struct SpeechSettings: View {
    @Environment(Narrator.self) private var narrator
    @State private var voices: [String] = []
    @State private var showingLibrary = false

    private var model: SpeechModel { SpeechModel.model(for: narrator.choice) }

    var body: some View {
        @Bindable var narrator = narrator
        Form {
            Section {
                LabeledContent("Speech model") {
                    HStack(spacing: 8) {
                        Text(model.name)
                        if !narrator.isEngineReady && narrator.choice != .system {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                LabeledContent("Speaking now", value: narrator.activeEngineName)
                Button("Model Library…") { showingLibrary = true }
            } header: {
                Text("Model")
            } footer: {
                // Say plainly which engine is live, rather than implying the
                // chosen one when the fallback is doing the work.
                if narrator.choice != .system && !narrator.isEngineReady {
                    Text("\(model.name) is not ready yet. The system voice speaks until it is.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let status = narrator.status {
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
            }

            if narrator.choice != .system {
                Section("Voice") {
                    Picker("Voice", selection: $narrator.voice) {
                        ForEach(voices, id: \.self) { voice in
                            Text(voice).tag(voice)
                        }
                    }
                    .disabled(voices.isEmpty)

                    HStack {
                        Text("Speed")
                        Slider(value: $narrator.speed, in: Narrator.slowest...Narrator.fastest, step: 0.05)
                        Text(narrator.speed, format: .number.precision(.fractionLength(2)))
                            .monospacedDigit()
                            .frame(width: 44)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingLibrary) {
            ModelLibraryView().environment(narrator)
        }
        .task(id: "\(narrator.choice)-\(narrator.isEngineReady)") {
            voices = await narrator.availableVoices()
        }
        // Speed needs no reaction here: it is a playback rate, applied the
        // moment it changes. Only a voice change invalidates cached audio.
        .onChange(of: narrator.voice) { Task { await narrator.applyVoiceSettings() } }
    }
}

struct PresentationSettings: View {
    @AppStorage("presenter.baseFontSize") private var baseFontSize: Double = 34

    var body: some View {
        Form {
            Section("Text size") {
                HStack {
                    Image(systemName: "textformat.size.smaller")
                    Slider(value: $baseFontSize, in: 22...56, step: 2)
                    Image(systemName: "textformat.size.larger")
                }
                Text("Sample slide text")
                    .font(.system(size: baseFontSize * 0.62))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct ClaudeSettings: View {
    @Environment(AgentSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Picker("Model", selection: $settings.model) {
                    ForEach(AgentSettings.models, id: \.alias) { model in
                        Text(model.name).tag(model.alias)
                    }
                }
            }

            Section("Binaries") {
                // A GUI app has almost no PATH, so discovery can fail and the
                // user needs a way to fix it.
                LabeledContent("claude") {
                    Text(settings.resolveClaudeBinary()?.path ?? "Not found")
                        .foregroundStyle(settings.resolveClaudeBinary() == nil ? .red : .secondary)
                        .font(.caption)
                        .textSelection(.enabled)
                }
                TextField("Override path", text: $settings.claudeBinaryOverride)

                LabeledContent("flow-mcp") {
                    Text(settings.resolveFlowMCPBinary()?.path ?? "Not found")
                        .foregroundStyle(settings.resolveFlowMCPBinary() == nil ? .red : .secondary)
                        .font(.caption)
                        .textSelection(.enabled)
                }
                TextField("Override path", text: $settings.flowMCPBinaryOverride)
            }

            Section {
                Toggle("Limit spend per revision", isOn: Binding(
                    get: { settings.maximumSpendUSD != nil },
                    set: { settings.maximumSpendUSD = $0 ? 1.0 : nil }
                ))
                if let budget = settings.maximumSpendUSD {
                    HStack {
                        Text("Maximum")
                        Slider(
                            value: Binding(
                                get: { budget },
                                set: { settings.maximumSpendUSD = $0 }
                            ),
                            in: 0.25...10, step: 0.25
                        )
                        Text(budget, format: .currency(code: "USD"))
                            .monospacedDigit()
                            .frame(width: 60)
                    }
                }
            } footer: {
                Text("Flow's Claude session can read your project and write only to Flow's plans. It cannot edit your code.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
