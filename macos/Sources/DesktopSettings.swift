import SwiftUI

struct DesktopSettings: View {
    @ObservedObject var logs: ConsoleLogStore
    @AppStorage("mac.animation") private var animation = true
    @AppStorage("mac.transitions") private var transitions = true
    @AppStorage("mac.atmosphere") private var atmosphere = true
    @AppStorage("mac.sound") private var sound = false
    @AppStorage("mac.volume") private var volume = 0.35
    @AppStorage("mac.numbers") private var numbers = true

    var body: some View {
        TabView {
            Form {
                ReadingControls().padding(.vertical, 6)
                Toggle("Use number keys for choices", isOn: $numbers)
            }.formStyle(.grouped).tabItem { Label("Reading", systemImage: "textformat.size") }
            Form {
                Section {
                    Toggle("Animate character portrait", isOn: $animation)
                    Toggle("Passage transitions", isOn: $transitions)
                    Toggle("Time of day and weather effects", isOn: $atmosphere)
                } header: { Text("Visual Effects") } footer: {
                    Text("Reduce Motion pauses animated portraits, transitions and weather effects.")
                }
                Section("Sound") {
                    Toggle("Ambient sound", isOn: $sound)
                    Slider(value: $volume, in: 0...1) { Label("Volume", systemImage: "speaker.wave.2") }.disabled(!sound)
                }
            }.toggleStyle(.switch).formStyle(.grouped).tabItem { Label("Immersion", systemImage: "moon.stars") }
            VStack {
                List(Array(logs.entries.enumerated()), id: \.offset) { _, line in
                    // A mod can log an entire data URL. Bound layout work and keep the full entry for copying.
                    let preview = line.prefix(512)
                    Text(verbatim: String(preview) + (preview.endIndex == line.endIndex ? "" : "…"))
                        .font(.system(.caption, design: .monospaced))
                        .lineLimit(4).textSelection(.enabled)
                        .contextMenu {
                            Button("Copy Full Entry") { copy(line) }
                        }
                }
                .listStyle(.inset)
                .overlay {
                    if logs.entries.isEmpty { ContentUnavailableView("No Log Entries", systemImage: "terminal") }
                }
                HStack {
                    Text("\(logs.entries.count) entries").foregroundStyle(.secondary)
                    Spacer()
                    Button("Copy All") {
                        copy(logs.entries.joined(separator: "\n"))
                    }
                    Button("Clear") { logs.clear() }
                }.disabled(logs.entries.isEmpty)
            }.padding().tabItem { Label("Logs", systemImage: "terminal") }
        }.frame(width: 500, height: 482)
    }

    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}
