import SwiftUI

struct ReadingControls: View {
    @AppStorage("mac.width") private var width = 820.0
    @AppStorage("mac.scale") private var scale = 1.0
    @AppStorage("mac.theme") private var theme = AppleThemeAppearance.dark
    @AppStorage("mac.font") private var font = AppleReadingFont.system

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ForEach(AppleThemeAppearance.allCases) { choice in
                    Button { theme = choice } label: {
                        Text("Aa")
                            .font(.system(size: 20, weight: .medium, design: design))
                            .foregroundStyle(choice == .light ? Color.black : .white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(choice.backdropColor, in: RoundedRectangle(cornerRadius: 10))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary.opacity(0.25)) }
                            .padding(3)
                            .overlay {
                                if theme == choice { RoundedRectangle(cornerRadius: 13).strokeBorder(Color.accentColor, lineWidth: 2) }
                            }
                    }
                    .buttonStyle(.plain)
                    .help(choice.label.replacingOccurrences(of: "iOS ", with: ""))
                    .accessibilityLabel(choice.label.replacingOccurrences(of: "iOS ", with: ""))
                    .accessibilityAddTraits(choice == theme ? .isSelected : [])
                }
            }
            Picker("Font", selection: $font) {
                ForEach(AppleReadingFont.allCases) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                Button { scale = max(0.8, scale - 0.05) } label: {
                    Image(systemName: "textformat.size.smaller")
                }.help("Decrease Text Size").accessibilityLabel("Decrease Text Size").disabled(scale <= 0.801)
                Slider(value: $scale, in: 0.8...1.5, step: 0.05) { Text("Text Size") }.labelsHidden()
                Button { scale = min(1.5, scale + 0.05) } label: {
                    Image(systemName: "textformat.size.larger")
                }.help("Increase Text Size").accessibilityLabel("Increase Text Size").disabled(scale >= 1.499)
                Text(scale, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 44)
            }
            HStack {
                Image(systemName: "text.aligncenter").foregroundStyle(.secondary)
                Slider(value: Binding(get: { width }, set: { width = ($0 / 20).rounded() * 20 }), in: 520...1600) { Text("Maximum Reading Width") }.labelsHidden()
                Text("\(Int(width)) pt").monospacedDigit().frame(width: 62, alignment: .trailing)
            }.help("Maximum Reading Width").accessibilityValue("\(Int(width)) points")
            HStack {
                Text(theme.label.replacingOccurrences(of: "iOS ", with: "")).foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { width = 820; scale = 1; theme = .dark; font = .system }
                    .disabled(width == 820 && abs(scale - 1) < 0.001 && theme == .dark && font == .system)
            }
        }
    }

    private var design: Font.Design {
        switch font {
        case .system: .default
        case .serif: .serif
        case .rounded: .rounded
        }
    }
}
