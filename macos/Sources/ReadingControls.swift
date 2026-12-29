import SwiftUI

struct ReadingControls: View {
    @AppStorage("mac.width") private var width = 820.0
    @AppStorage("mac.scale") private var scale = 1.0
    @AppStorage("mac.theme") private var theme = AppleThemeAppearance.dark
    @AppStorage("mac.font") private var font = AppleReadingFont.serif

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("The town is quiet this morning.")
                .font(.system(size: 17 * scale, design: design))
                .foregroundStyle(theme == .light ? Color.black : Color.white)
                .frame(maxWidth: .infinity, minHeight: 55)
                .padding(.horizontal, 12).multilineTextAlignment(.center)
                .background(theme.backdropColor, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Reading preview")
            HStack(spacing: 10) {
                ForEach(AppleThemeAppearance.allCases) { choice in
                    Button { theme = choice } label: {
                        Text("Aa")
                            .font(.system(size: 20, weight: .medium, design: design))
                            .foregroundStyle(choice == .light ? Color.black : .white)
                            .frame(maxWidth: .infinity, minHeight: 38)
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
                ForEach(AppleReadingFont.allCases) { option in
                    Text(option == .serif ? "Serif" : option == .rounded ? "Rounded" : "System").tag(option)
                }
            }.pickerStyle(.segmented).labelsHidden()
            Divider()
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
                Button("Reset") { width = 820; scale = 1; theme = .dark; font = .serif }
                    .disabled(width == 820 && abs(scale - 1) < 0.001 && theme == .dark && font == .serif)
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
