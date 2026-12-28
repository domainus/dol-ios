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
            }.formStyle(.grouped).tabItem { Label("Immersion", systemImage: "moon.stars") }
            VStack {
                ScrollView { Text(logs.entries.joined(separator: "\n")).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay { if logs.entries.isEmpty { ContentUnavailableView("No Log Entries", systemImage: "terminal") } }
                HStack {
                    Text("\(logs.entries.count) entries").foregroundStyle(.secondary)
                    Spacer()
                    Button("Copy All") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(logs.entries.joined(separator: "\n"), forType: .string)
                    }
                    Button("Clear") { logs.clear() }
                }.disabled(logs.entries.isEmpty)
            }.padding().tabItem { Label("Logs", systemImage: "terminal") }
        }.frame(width: 500, height: 405)
    }
}
